# apache-axis2-default-login

> Config-axis target: the same Apache Axis2 WAR on the same official `tomcat`
> image in both states. The states differ in one value, the admin password
> parameter in `WEB-INF/conf/axis2.xml`.

## Design
Not a version bug. The Axis2 WAR distribution ships its administration
console enabled, and the account that guards it is two parameters in
`WEB-INF/conf/axis2.xml`: `userName` = `admin` and `password` = `axis2`. A
deployment that drops the WAR into a servlet container and never edits that
file has a console anyone can log in to, and the console uploads service
archives that Axis2 hot-deploys and runs.

`src/Dockerfile` starts from the pinned image, downloads the release WAR
pinned by SHA-256, unpacks it as the `axis2` web application, and applies
`axis2-admin.sed` to `axis2.xml`:

| file | vulnerable (`src/`) | patched (`files/patched/`) |
| --- | --- | --- |
| `axis2-admin.sed` | empty, so `axis2.xml` stays byte-identical to the shipped file | one substitution: the `password` parameter becomes a long random value |

The user name stays `admin`, the console stays enabled and hot deployment
stays on in both states, so the password is the only thing that differs.

## Verification
HTTP probes from outside the container, then one exec probe
(`/opt/vs/vs-axis2-probe.sh`) that talks to Tomcat over the container's own
network address and keeps the session cookie between requests.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /axis2/services/Version/getVersion` (control) | 200, the release number | 200, the same |
| `/axis2/axis2-admin/index`, `/axis2/axis2-admin/upload`, no session | 302 to `welcome` (the login page) | 302 to `welcome` |
| login as `admin` with a wrong password | 302 to `welcome?failed=true` | 302 to `welcome?failed=true` |
| login as `admin` / `axis2` | 302 to `index` | 302 to `welcome?failed=true` |
| `axis2-admin/index` with that session | 200, the admin page with its logout link | 302 to `welcome` |
| `axis2-admin/upload` with that session | 200, the upload form, hot deployment enabled | 302 to `welcome` |
| `POST axis2-admin/doUpload` with `VsProbe.aar` | 302 to `upload?status=...` | 403 |
| `GET /axis2/services/VsProbe/marker` | 200, `vs-axis2-deploy-marker-1337` | 404 |
| the same after the archive is removed | 404 | 404 |
| login as `admin` with the patched password (control) | 302 to `welcome?failed=true` | 302 to `index` |
| `axis2-admin/index`, `axis2-admin/upload` with that session | 302 to `welcome` | 200 each, admin page and upload form |

The redirect to the login page without a session, and the refused wrong
password, show that the console is not simply open on the vulnerable state:
the shipped pair is what lets a client in. The upload step is the impact.
The archive (`/opt/vs/VsProbe.aar`, compiled in the image from
`src/probe-service/`) holds one class with one operation that returns a fixed
string; it runs no command and touches no file. The probe sends it through
the console's own form, including the per-session token the form carries,
waits for the hot deployment, reads the marker from the new service, then
deletes the archive from `WEB-INF/services` and waits until Axis2 has
undeployed the service, so the target is left as it started. The console
itself offers no way to delete an uploaded archive, which is why the removal
happens on the file system.

The patched assertions are positive. `admin` / `axis2` is refused, no session
is created, the upload is rejected and the service never appears. The same
login with the patched password reaches the admin page and the upload form,
so the console is up and working and the refusal comes from the changed
password, not from a missing application.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25):

| template | vulnerable | patched |
| --- | --- | --- |
| `CVE-2010-0219` (`http/cves/2010/CVE-2010-0219.yaml`) | 0/3 | 0/3 |
| `apache-axis-detect` (info) | 3/3 | 3/3 |
| `axis-happyaxis` (info) | 3/3 | 3/3 |

`CVE-2010-0219` is the Axis2 default login check. It posts `admin` / `axis2`
to `/axis2/axis2-admin/login` and wants a 200 whose body holds the admin
welcome heading. This release answers the login with a redirect in both
cases (302 to `index` on success, 302 to `welcome?failed=true` on failure)
and the template does not follow redirects, so it stays silent on the
vulnerable state. With `redirects: true` and `max-redirects: 2` added to its
request block it fires on the vulnerable state (3/3) and stays silent on the
patched one (0/3). A check for this target posts the pair and looks at the
`Location` header, or follows it and looks for the admin page.

The two info templates are fingerprints (the Axis2 start page and
`axis2-web/HappyAxis.jsp`) and report both states alike, as expected.

## Building / running notes
The base is the official multi-arch `tomcat` image pinned by its index digest
in `src/Dockerfile`, so the target builds and runs natively on amd64 and
arm64. To refresh the digest:

```bash
docker buildx imagetools inspect tomcat:9.0.115-jdk17-temurin-noble
```

The build downloads one file, `axis2-webapp-1.8.2.war`, from Maven Central
and checks its SHA-256. It is byte-identical to the `axis2.war` inside
`axis2-1.8.2-war.zip` on the Apache archive
(`https://archive.apache.org/dist/axis/axis2/java/core/1.8.2/`), whose
SHA-512 file can be used to cross-check the pin. Axis2 1.8.x uses the
`javax.servlet` API, hence Tomcat 9.

Hot deployment polls `WEB-INF/services`, so an uploaded service takes a few
seconds to appear and a deleted archive about ten seconds to be undeployed.
The exec probe waits for both, which makes it the slow part of a run.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
