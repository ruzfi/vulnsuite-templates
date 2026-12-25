# tomcat-manager-default-login

> Config-axis target: the same official `tomcat` image in both states, with
> the Manager application enabled. The states differ in one password and in
> whether the manager's address valve is active.

## Design
Not a version bug. The official image ships its web applications under
`webapps.dist` and starts with an empty `webapps`, and upstream's
`tomcat-users.xml` defines no user at all, so the Manager is unreachable out
of the box twice over. It becomes a way in when an operator enables it, lifts
the address restriction so it can be used from another machine, and gives it
an account with a guessable password.

`src/Dockerfile` starts from the pinned image, copies `ROOT` and `manager`
from `webapps.dist` into `webapps`, and installs two files:

- `tomcat-users.xml`: upstream's file plus the `manager-gui` and
  `manager-script` roles and one `tomcat` user holding both.
- `manager-context.xml` (installed as `webapps/manager/META-INF/context.xml`):
  upstream's file for the manager.

| file | vulnerable (`src/`) | patched (`files/patched/`) |
| --- | --- | --- |
| `tomcat-users.xml` | password `tomcat` | a long random password, same user and roles |
| `manager-context.xml` | the `RemoteCIDRValve` element commented out | byte-identical to the file the image ships (`allow="127.0.0.0/8,::1/128"`) |

The patched state is the documented configuration: the manager answers
loopback only, and the account that can use it has a password that is in no
wordlist. Nothing else differs, and the manager stays enabled and working in
both states.

## Verification
HTTP probes from outside the container, then one exec probe
(`/opt/vs/vs-manager-probe.sh`) that talks to Tomcat twice: over the
container's own network address, which the valve treats like any remote
client, and over `127.0.0.1`.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /` (control) | 200, the Tomcat welcome page | 200, the same page |
| `/manager/html`, `/manager/text/list`, no credentials | 401 with the manager's Basic challenge | 403 `Access Denied` from the valve, no challenge |
| `/manager/html` as `tomcat` with a wrong password | 401 | 403 |
| `/manager/html`, `/manager/text/list` as `tomcat:tomcat` | 200, `OK - Listed applications` | 403 |
| `PUT /manager/text/deploy?path=/vsprobe` as `tomcat:tomcat` | 200, `OK - Deployed application` | 403 |
| `GET /vsprobe/index.txt` | 200, the marker text | 404 |
| `/manager/text/undeploy?path=/vsprobe` as `tomcat:tomcat` | 200, `OK - Undeployed application` | 403 |
| `GET /vsprobe/index.txt` again | 404 | 404 |
| loopback: no credentials | 401 | 401 |
| loopback: list, deploy, undeploy as `tomcat:tomcat` | 200 each | 401 each |
| loopback: list with the patched password (control) | 401 | 200, `OK - Listed applications`, no `/vsprobe` entry |

The 401 without credentials on the vulnerable state shows the manager is not
simply open: the weak account is what lets a client in. The deploy step is
the impact, shown without running any code of ours: the WAR
(`/opt/vs/vsprobe.war`, built in the image from `src/marker/index.txt`) holds
one static text file and no JSP or servlet, it is served by Tomcat's default
servlet, and it is undeployed again in the same run, so the target is left as
it started.

The patched assertions are positive. From a remote address every manager
request ends at the valve with 403 before authentication is even tried. Over
loopback, where the valve lets the request through, `tomcat:tomcat` is
refused with 401 for list, deploy and undeploy, and the same list request
with the patched password answers 200. That control shows the manager is up
and working, so the refusals come from the valve and the password, not from
a missing application.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:tomcat-default-login` fires on the vulnerable state (3/3, reporting
  `tomcat` / `tomcat`) and stays silent on the patched one (0/3). It requests
  `/manager/html` with a list of well-known pairs and wants a 200 with the
  manager's server information table.
- `nuclei:apache-tomcat-exposed` (info) fires on the vulnerable state (3/3,
  on `/manager/status`, which answers 401 with a body naming
  `tomcat-users.xml`) and stays silent on the patched one (0/3), where the
  valve answers 403.
- `nuclei:apache-tomcat-manager-path-normalization` (info) also fires on the
  vulnerable state only (3/3 against 0/3). It is not listed in `detected_by`
  because it reports a reverse-proxy path normalization issue, and here it
  only matches because the manager is directly reachable.
- `nuclei:tomcat-detect` (info) reads the version from the welcome page in
  both states (3/3 each), as expected for a fingerprint.

## Building / running notes
The base is the official multi-arch `tomcat` image pinned by its index digest
in `src/Dockerfile`, so the target builds and runs natively on amd64 and
arm64. The build downloads nothing. To refresh the digest:

```bash
docker buildx imagetools inspect tomcat:10.1.63-jdk21-temurin-noble
```

The realm in the image's `server.xml` is the stock `LockOutRealm`, which
locks a user out for five minutes after five failed logins in a row. The
exec probe makes at most three failed attempts for `tomcat` before a
successful one resets the count, so repeated runs do not trip it; a scanner
that sprays many passwords at the `tomcat` user can.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
