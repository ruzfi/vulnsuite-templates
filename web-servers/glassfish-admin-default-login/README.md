# glassfish-admin-default-login

> Config-axis target: the same official Eclipse GlassFish image in both
> states. The states differ in one environment variable, the admin password.

## Design
Not a version bug. The release zip ships `domain1` with an empty admin
password and secure admin off, and in that form the server refuses
administration from any address but loopback. The official container image
(`ghcr.io/eclipse-ee4j/glassfish`) is built differently so that it can be
administered from outside the container: secure admin is enabled, and because
GlassFish refuses to enable it for an account with an empty password, the
image sets the admin password to `admin`. A container started from the image
with no further configuration therefore answers remote administration over
TLS on port 4848 with a published password.

| | vulnerable | patched |
| --- | --- | --- |
| image | the pinned image, as shipped | the same pinned image |
| `AS_ADMIN_PASSWORD` | unset, so the password stays `admin` | a long random value |

The image's own entrypoint reads `AS_ADMIN_PASSWORD` and runs
`asadmin change-admin-password` before the server starts, which is the
documented way to set the password. Nothing else differs: secure admin stays
on and the console and the REST management API stay reachable in both states.

Both states overlay one file, `files/common/vs-admin-probe.sh`, to
`/opt/vulnsuite/vs-admin-probe.sh` for the exec probe.

## Verification
Two HTTP probes from outside the container against the REST management API
(`/management/domain/version`), then one exec probe that talks to the server
over the container's own network address, which the server treats like any
remote client.

| request | vulnerable | patched |
| --- | --- | --- |
| `version`, no credentials | 401, `WWW-Authenticate: BASIC` | 401, the same |
| `version` as `admin` with a wrong password, and with an empty one | 401 each | 401 each |
| `version` as `admin:admin` | 200, version number `7.1.0` | 401, `Invalid user name or password` |
| list applications as `admin:admin` | 200 | 401 |
| `POST /management/domain/applications/application` (deploy `vsprobe.war`) as `admin:admin` | 200, `SUCCESS` | 401, `FAILURE` |
| `GET http://<target>:8080/vsprobe/index.txt` | 200, the marker text | 404 |
| `DELETE .../application/vsprobe` as `admin:admin` | 200, `SUCCESS` | 401, `FAILURE` |
| `GET /vsprobe/index.txt` again | 404 | 404 |
| `version` and list with the configured password (control) | 200, no `vsprobe` entry | 200, no `vsprobe` entry |

The 401 without credentials, with a wrong password and with an empty password
on the vulnerable state shows the API is not simply open: the published pair
is what lets a client in. The deploy step is the impact, shown without running
any code of ours: the WAR is built inside the container at probe time with the
JDK's `jar` tool, holds one static text file and no JSP or servlet, is served
by the default servlet on the application listener, and is undeployed again in
the same run, so the target is left as it started.

The patched assertions are positive. Every request with `admin:admin` is
answered by the server itself with 401 and its own error message, and the last
line repeats the read-only requests with the password the container was
started with (the entrypoint writes it to `/password.txt` for `asadmin`) and
gets 200. That control shows the management API is up and working, so the
refusals come from the password and not from a server that did not start.

## Detection
`detection: custom-only`. The nuclei-templates checkout (nuclei v3.11.1,
2026-12-25) has no default-login template for the GlassFish administration
console or its REST API; the GlassFish templates it holds are version-specific
CVE checks and `default-glassfish-server-page`, which looks at the welcome
page of the application listener. The non-CVE templates that mention GlassFish
were run three times against port 4848 of each state and reported nothing
about the login in either one (the only hit, in both states, was an unrelated
product label from the generic fingerprint collection). Use your own probe: a
`GET /management/domain/version` with `Authorization: Basic` for
`admin:admin` and `Accept: application/json` separates the states (200
against 401).

## Building / running notes
The base is the official multi-arch image pinned by its index digest, so the
target runs natively on amd64 and arm64. Nothing is downloaded at build time.
To refresh the digest:

```bash
docker buildx imagetools inspect ghcr.io/eclipse-ee4j/glassfish:7.1.0
```

Port 4848 speaks TLS with the self-signed certificate the image ships; a
plain HTTP request to it is redirected to HTTPS. The administration console
application is loaded on the first request to `/`, which answers 202 until it
is ready, so the healthcheck waits for the REST API's 401 instead. Port 8080
is the application listener, declared only so the deployed marker can be
fetched. GlassFish has no login lockout by default, so repeated runs and
password spraying do not lock the account.

The patched password is a fixed random string in the contract, not a secret:
it only has to be absent from every wordlist.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
