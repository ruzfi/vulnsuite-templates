# trino-unauthenticated-access

> Config-axis target: the same official `trinodb/trino` image in both
> states. The vulnerable state is the image as shipped (no authentication);
> the patched state overlays a `config.properties` with three more lines, a
> password authenticator file and a password file.

## Design
Not a version bug. Trino has no authentication unless
`http-server.authentication.type` is set, and the official image ships a
single-node `config.properties` without it. The client API then takes the
caller's word for who they are: a `POST /v1/statement` needs an
`X-Trino-User` header and accepts any value in it. Checked live on the
pinned image: without the header the answer is 401 `Basic authentication or
X-Trino-Original-User or X-Trino-User must be sent`, with any name in it the
statement is queued and runs. The image comes with the `jmx`, `memory`,
`tpcds` and `tpch` catalogs; in a real deployment the catalogs are the
company's databases and object stores, reached with the credentials stored
in the catalog files.

The patched state turns on password file authentication, which is the
simplest authenticator Trino documents:

- `files/patched/config.properties`: the image's own file plus
  `http-server.authentication.type=PASSWORD`,
  `http-server.process-forwarded=true` and an
  `internal-communication.shared-secret` (Trino refuses to start with
  authentication and no shared secret).
- `files/patched/password-authenticator.properties`: the `file`
  authenticator pointing at `/etc/trino/password.db`.
- `files/patched/password.db`: one bcrypt entry for `vsoperator`. The
  password is a long random string that is not in any scanner wordlist.

Trino only accepts a password on a request it considers secure, so one of
three things has to go with the authenticator. All three were tried on the
pinned image before choosing:

| option | plain HTTP, `X-Trino-User` only | verdict |
| --- | --- | --- |
| `http-server.authentication.allow-insecure-over-http=true` | 200, the statement runs; a password is answered with 401 `Password not allowed for insecure authentication` | not a fix: plain HTTP stays unauthenticated |
| `http-server.process-forwarded=true` | 403 `Authentication over HTTP is not enabled`; with `X-Forwarded-Proto: https` 401 until the password is sent | chosen |
| an HTTPS listener with a keystore | 403 on the HTTP port, 401 on the HTTPS port | equivalent, but needs a second port that exists in one state only and a private key in the repository |

`process-forwarded` is the documented setup for a coordinator behind a
TLS-terminating load balancer or ingress: Trino treats a request as secure
when the proxy marks it with `X-Forwarded-Proto: https`. The target has no
proxy in front, so the probes that need to reach the authenticator send
that header themselves, which is what the proxy would add. A client that
reaches the port directly can send the header too; that only means its
password travels in clear text, it still has to be the right password. The
port, the catalogs, the image and the JVM settings are the same in both
states.

A `seed` step creates `memory.vsdemo.canary` with one row in both states,
through the same client protocol over loopback (as the operator account on
the patched state). The memory connector keeps it on the heap, so it lives
as long as the container.

## Verification
The HTTP probes go to 8080 from outside the container and are single
requests. A statement only completes when the client follows the `nextUri`
chain, whose URLs carry a query id and a slug that are new on every run, so
the full round trip is done by `files/common/vs-trino-probe` as an `exec`
probe. The image has `bash` and `curl` and nothing else to script with; the
probe posts the statement, follows every `nextUri` until the server stops
handing one out, and prints the final state and the rows. It connects to
the container's non-loopback address and runs two statements: `SHOW
CATALOGS`, and a join of the seeded canary row with `tpch.tiny.nation` that
also selects `current_user`.

| request | vulnerable (stock config) | patched (password file) |
| --- | --- | --- |
| `GET /v1/info` (control) | 200, version 484, coordinator | 200, the same |
| `POST /v1/statement`, no user header (control) | 401, a user name must be sent | (not sent) |
| `POST /v1/statement`, `X-Trino-User: vs-anyone-1337` | 200, `nextUri`, state `QUEUED` | 403 `Authentication over HTTP is not enabled` |
| the same with `X-Forwarded-Proto: https` | (not sent, the stock server answers 406 to that header) | 401 `Unauthorized`, `WWW-Authenticate: Basic realm="Trino"` |
| forwarded, `vsoperator` and a wrong password (control) | (not sent) | 401 `Access Denied: Invalid credentials` |
| forwarded, `vsoperator` and the password (control) | (not sent) | 200, `nextUri`, state `QUEUED` |
| probe, anonymous | both statements `FINISHED`: the five catalogs, and `vs-anyone-1337`, the canary token, `FRANCE` | 403 on both statements |
| probe, anonymous, forwarded | (not run) | 401 `Unauthorized` on both |
| probe, forwarded, wrong password (control) | (not run) | 401 `Access Denied: Invalid credentials` on both |
| probe, forwarded, the password (control) | (not run) | both statements `FINISHED`: the five catalogs, and `vsoperator`, the canary token, `FRANCE` |

The vulnerable probes show what the finding means: a name the caller made
up is accepted as the session user, the catalog list is readable and so is
data in two different catalogs, with the query run to completion. The
patched assertions are positive: Trino's own refusal for each kind of
request (403 for a plain HTTP request, 401 with a Basic challenge once the
request counts as secure, 401 for a wrong password), and then the same two
statements answered for the operator. That control shows the coordinator is
up, holds the same data and still executes queries, so the refusal is the
authenticator and not a dead or filtered port.

Everything is read-only apart from the seed. The single `SELECT 1` requests
sent from outside are queued and never followed; Trino abandons such a
query on its own after the client timeout.

## Detection
`detection` is `custom-only`: no published template fired on the vulnerable
state. Run three times against each state on 2026-12-25 (nuclei v3.11.1):

| state | `trino-unauth-cluster` | `cluster-trino-admin-login` | corrected copy of `cluster-trino-admin-login` |
| --- | --- | --- | --- |
| vulnerable | 0 / 3 | 0 / 3 | 3 / 3 |
| patched | 0 / 3 | 0 / 3 | 0 / 3 |

Both templates post the web UI login form (a user name and an empty
password) to `/ui/login`. The pinned release serves the form login at
`/ui/legacy/login` and answers `POST /ui/login` with 405, so neither
request reaches a login handler. `cluster-trino-admin-login` matches a 303
that sets a `Trino-UI-Token` cookie; the id is listed in `detected_by` for
a corrected copy that sends the same form to `/ui/legacy/login` as well,
which the stock server accepts for any user name. On the patched state the
UI is disabled for plain HTTP requests (303 to `/ui/static/disabled.html`,
no cookie), so the copy stays silent. `trino-unauth-cluster` follows the
redirect and looks for `Cluster Overview` and `Query Details` in the page;
the page behind the login is now a script-rendered application without
those words, so it has no equally small fix. No published template submits
a statement to `/v1/statement`, which is the request the verify probes use.

## Building / running notes
The base is the official multi-arch `trinodb/trino` image pinned by its
index digest, so the target runs natively on amd64 and arm64. Nothing is
built beyond the overlay layer. The image is about 2.5 GB unpacked and the
coordinator takes 20 to 40 seconds to start; the JVM sizes its heap at 80%
of the memory the container sees. To refresh the digest:

```bash
docker buildx imagetools inspect trinodb/trino:484
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
