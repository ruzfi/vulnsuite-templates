# apache-nifi-unauthenticated-access

> Config-axis target: the official Apache NiFi image in both states,
> differing only by environment variables: unsecured HTTP
> (`NIFI_WEB_HTTP_PORT`) or the shipped default, HTTPS with the single user
> login.

## Design
Not a version bug. NiFi lets a user who may add restricted components run
operating system commands (ExecuteProcess, ExecuteStreamCommand and
others); that is a feature. When NiFi listens on plain HTTP it has no login
at all and treats every client as an anonymous user who holds every
permission, so the feature is open to the network. Both states run the
multi-arch `apache/nifi` image pinned by digest, started by the image's own
start script, with nothing added except the probe script.

- vulnerable: `NIFI_WEB_HTTP_PORT=8080`. The start script clears the HTTPS
  settings and the keystore and serves the UI and the REST API over HTTP.
  This is how NiFi started out of the box before the single user login was
  introduced, and it is still a common way to run the container.
- patched: no HTTP port. The start script generates a self-signed
  certificate, serves HTTPS and enables the single user login provider with
  the account from `SINGLE_USER_CREDENTIALS_USERNAME` and
  `SINGLE_USER_CREDENTIALS_PASSWORD` (`vsadmin`, with a long random
  password that is in no scanner wordlist). `NIFI_WEB_HTTPS_PORT=8080`
  moves HTTPS from its default 8443 to the port the vulnerable state uses,
  because a contract declares one primary port for both states.

What the patched state does and does not cover:

- The single user holds every permission and can still run commands, which
  the control below shows. Separating users needs another login and
  authorization provider (LDAP, OIDC, client certificates with policies).
- The port is declared as `http`, so on patched the printed target URL
  (`http://127.0.0.1:<port>`) reaches a TLS listener and gets no HTTP
  answer. Use `https://` there.
- With HTTPS on, NiFi answers only requests whose `Host` header names an
  address it knows (its hostname, its container address, `localhost`, each
  with port 8080). Through the published host port a client gets NiFi's
  "invalid host header" page unless it sends such a header. NiFi does not
  check the header in HTTP mode.

## Verification
On vulnerable, an `http` probe from outside asks `/nifi-api/flow/current-user`
and expects the anonymous identity with write permission on restricted
components. An `exec` probe (`vs-nifi-probe`, bash with the image's `curl`
and `jq`) then uses the REST API on the container's hostname (not
loopback), as a network client would:

| line | step | vulnerable | patched, no credentials | patched, `vsadmin` (control) |
| --- | --- | --- | --- | --- |
| `config` | `GET /access/config` | 200, `supportsLogin=false` | 200, `supportsLogin=true` | 200, `supportsLogin=true` |
| `login` | `POST /access/token` | not sent | not sent | 201, a bearer token |
| `whoami` | `GET /flow/current-user` | 200, `anonymous` | 401 | 200, `vsadmin` |
| `processor` | `POST /process-groups/root/processors` (ExecuteProcess) | 201, `VALID` | 401 | 201, `VALID` |
| `connect` | create a funnel and a connection to it | 201 | not reached | 201 |
| `run` | `PUT /processors/<id>/run-status` (`RUN_ONCE`) | 200 | not reached | 200 |
| `output` | list the queue and download the flowfile content | `vs-nifi-1337 by nifi` | not reached | `vs-nifi-1337 by nifi` |
| `cleanup` | empty the queue, delete connection, funnel, processor | 200, 200, 200, then 404 | not reached | 200, 200, 200, then 404 |

The processor runs `sh -c 'echo vs-nifi-$((7*191)) by $(id -un)'` once. The
output shows that a shell ran on the NiFi host: the arithmetic was evaluated
and the user is the one the service runs as. The probe reads it back through
the API (the flowfile queued in front of the funnel), so nothing on the
container's file system is consulted. The command writes no file and opens
no connection, and the probe deletes everything it created and checks that
the processor is gone, so the flow is empty again afterwards.

On patched the probe runs three times. Without credentials it stops at the
first refused write (401). With a wrong password the token request is
refused (400) and it stops there. With the configured credentials the whole
sequence works as on vulnerable, which shows the patched server is up and
its API works, so the refusals come from authentication and not from a
broken service.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state; patched was scanned as `http://`, as `https://`, and as
`https://` with a `Host` header NiFi accepts:

| template | vulnerable | patched |
| --- | --- | --- |
| `apache-nifi-unauth` (`/nifi-api/access/config`, high) | fires 3/3 | silent 3/3 |
| `apache-nifi-rce` (`/nifi-api/process-groups/root`, critical) | fires 3/3 | silent 3/3 |
| `apache-nifi-detect` (info) | fires | fires over `https://` with an accepted `Host` header |
| `CVE-2024-56512` (medium) | fires | silent |

`apache-nifi-detect` reports the product, which both states expose at
`/nifi-api/access/config`, so it does not tell the states apart.
`CVE-2024-56512` reads two API paths without credentials; it fires here
because the API is open, not because of that flaw, and is not listed in
`detected_by`.

## Building / running notes
The image is about 1.5 GB compressed per architecture (tag `heavy`). NiFi
needs one to three minutes to start; the healthcheck is a TCP check on
8080 (the same in both states) and the probe then waits for the API. Each
run starts from an empty flow.

To refresh the pinned digest:

```bash
docker buildx imagetools inspect apache/nifi:1.28.1 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
