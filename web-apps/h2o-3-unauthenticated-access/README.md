# h2o-3-unauthenticated-access

> Config-axis target: one H2O-3 image in both states, differing only by
> whether the server is started with `-hash_login` and a realm file.

## Design
Not a version bug. Both states run the same image, built in `src/` from the
unmodified `h2o.jar` of the 3.44.0.3 release on a digest-pinned
`eclipse-temurin:17-jre`, as a single-node cluster under the unprivileged
user `h2o`; the state only adds the login option:

| state | command | effect |
| --- | --- | --- |
| vulnerable | `java -jar h2o.jar -port 54321 -name vs-h2o -flatfile ...` | the image default command, which is how H2O-3 starts when no login option is given. Flow and every REST route are served to every client. |
| patched | the same command plus `-hash_login -login_conf /opt/h2o/conf/realm.properties` | every request needs the HTTP Basic credential of the realm file (401 with `WWW-Authenticate: basic realm="H2O"` otherwise). The realm file is overlaid in this state only; the password is fixed in the contract only so the control probe can present it. |

Why the toggle is the login option and not a newer release: release 3.46.0.1
added a default `-file_deny_glob` list (`/bin/*`, `/etc/*`, `/var/*`,
`/usr/*`, `/proc/*` and dot files) in answer to the report in `vuln_refs`.
Tried here on 3.46.0.1, `GET /3/ImportFiles?path=/etc/passwd` is then
refused with `access denied`, but the same anonymous client still imports
the directory (`path=/etc`), which registers `nfs://etc/passwd` and lets
`/3/ParseSetup` return its content, and files outside the list or more than
one level below a listed directory (`/etc/ssl/openssl.cnf`) are imported
directly. The filter narrows one request, the API stays open, so a version
pair would leave the patched state readable. Requiring a login closes it.
3.44.0.3 is the last release without the filter.

## Verification
One `exec` probe (`vs-h2o-probe`, bash and curl, which the base image ships)
acts as a network client on the container's non-loopback address, and `http`
probes repeat the stateless requests from outside.

| step | vulnerable | patched, no credentials | patched, with the credential (control) |
| --- | --- | --- | --- |
| `GET /3/Cloud` | 200, version `3.44.0.3` | 401, `basic realm="H2O"` | 200, the version |
| `GET /3/Typeahead/files?src=/home/h2o/` | 200, lists `/home/h2o/vs-service-token` | not reached (401 over `http`) | 200, the listing |
| `GET /3/ImportFiles?path=/home/h2o/vs-service-token` | 200, frame key `nfs://home/h2o/vs-service-token` | not reached (401 over `http`) | 200, the key |
| `POST /3/ParseSetup` for that key | 200, the preview holds `vs-h2o-token-5e1f9c3a7b2d4860` | not reached (401 over `http`) | same as vulnerable |
| the same two requests for `/etc/passwd` | 200, the preview holds the `root` line | not reached | same as vulnerable |
| `DELETE /3/Frames/<key>` for both keys, `GET /3/Frames` | 200, the frame list is empty | not reached | same as vulnerable |

`/home/h2o/vs-service-token` is a fake token planted by the build, mode 0600
and owned by the user H2O runs as, so reading it shows the reach of the
request (any file that user can read), not only world-readable files. The
token has no file extension on purpose: H2O takes a trailing `.txt` in
`/3/Frames/<key>` for a response format and answers the delete with 412.

`ImportFiles` only registers a lazy key for the file and `ParseSetup` only
previews it; no frame is parsed, nothing is written to disk and no file is
changed. The probe deletes the two keys it registered and checks that the
frame list is empty again.

On the patched state the anonymous probe stops at the first request (401),
four `http` probes show that `Cloud`, `Typeahead`, `ImportFiles` and
`ParseSetup` are each answered with 401 and without the data, and two more
send `/3/Cloud` with a wrong password (401) and the right one (200). The
control then repeats the whole sequence with the credential, which shows the
patched server is up and still imports local files for a logged-in user, so
the refusals come from the login and not from a broken or filtered server.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `CVE-2023-6038` (`ImportFiles` then `ParseSetup` for `/etc/passwd`) | fires 3/3 | silent 3/3 |
| `h2o-arbitary-file-read` (`/3/Typeahead/files?src=/`) | fires 3/3 | silent 3/3 |
| `h2o-dashboard` (Flow page and the `X-H2o-*` headers) | fires 3/3 | silent 3/3 |
| `basic-auth-detect` (info) | silent 3/3 | fires 3/3 |

All three H2O templates send no credentials, so the patched server answers
each of their requests with 401. `CVE-2023-6038` leaves the frame key
`nfs://etc/passwd` on the vulnerable server after a run; the verify probe
removes that key as one of its own.

## Building / running notes
The image is about 900 MB as Docker reports it (the server jar alone is 265 MB) and starts in a
few seconds. The build downloads the `h2o` 3.44.0.3 sdist from PyPI (265 MB),
checks it against `src/SHA256SUMS`, takes `h2o/backend/bin/h2o.jar` out of it
unmodified and checks the jar too. No package is installed in either stage,
and the jar is architecture independent, so the image builds the same on
amd64 and arm64. The official `h2oai/h2o-open-source-k8s` image is
amd64-only, which is why it is not the base.

H2O-3 nodes find each other by multicast and a node exits when a node of
another build answers. `-flatfile` with a fixed member list turns multicast
discovery off, so the target neither joins nor is stopped by another H2O on
the same Docker network. The log line `Flatfile configuration does not
include self` is expected. The XGBoost native library warnings at boot are
harmless here. The healthcheck is a TCP check on 54321 because every HTTP
path answers 401 on the patched state; the probe waits for `/3/Cloud` to
answer before it starts.

Refresh the pinned base digest with:

```bash
docker buildx imagetools inspect eclipse-temurin:17-jre-jammy | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
