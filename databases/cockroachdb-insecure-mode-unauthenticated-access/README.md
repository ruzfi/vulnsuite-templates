# cockroachdb-insecure-mode-unauthenticated-access

> Config-axis target: the same official `cockroachdb/cockroach` image in both
> states. The vulnerable state runs `start-single-node --insecure`; the
> patched state runs `start-single-node` in secure mode, with generated
> certificates and one SQL user with a password.

## Design
Not a version bug. `--insecure` is a documented start flag meant for local
testing. It turns off TLS and every form of authentication at once: the SQL
port accepts any user name, including `root`, without a password or client
certificate, and the DB Console serves its pages and its admin, status and
SQL HTTP APIs over plain HTTP to anyone. The server listens on every
interface by default, so a node started that way hands the `root` admin user
to whoever can reach 26257 or 8080.

- vulnerable: `start-single-node --insecure`.
- patched: `start-single-node` without the flag, plus `COCKROACH_USER` and
  `COCKROACH_PASSWORD`. On first start the image entrypoint creates a CA, a
  node certificate and a `root` client certificate in `/cockroach/certs`,
  then creates the user `vsadmin` with that password and grants it `admin`.
  `root` has no password, so it can only log in with its client certificate,
  which never leaves the container. The password is a long random string
  that is not in any scanner wordlist. The listen addresses, the ports and
  the data are the same, so the only difference is that a client has to use
  TLS and authenticate.

Both states overlay `files/common/vs-seed.sql` into
`/docker-entrypoint-initdb.d/`, which the entrypoint runs once against the
empty store. It creates the `vsdemo` database with one canary row in
`canary`, so there is real data to read in both states.

The entrypoint opens the ports before it has created the user and run the
seed, and writes `/cockroach/init_success` when it is done. The `seed` step
(`files/common/vs-wait-init`) only waits for that file, so no probe runs
against a half-initialised node.

## Verification
The `net` probe sends a protocol 3.0 StartupMessage for user `root` and
database `vsdemo` in clear text, with nothing that could authenticate it.

| step | vulnerable (`--insecure`) | patched (secure mode) |
| --- | --- | --- |
| StartupMessage | AuthenticationOk (`R`, length 8, code 0), then the ParameterStatus block with `crdb_version` v24.2.4 and `session_authorization` = `root`, then ReadyForQuery | ErrorResponse, SQLSTATE `08P01`, `node is running secure mode, SSL connection required`, and nothing after it |
| simple Query for the canary row on the same connection | a DataRow with the canary token, `SELECT 1`, ReadyForQuery | (not sent, there is no session) |

The `http` probes go to the console port from outside the container.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /_admin/v1/databases` | 200, the database list including `vsdemo` | 307 to the same path on `https://`, no database name in the body |
| `POST /api/v2/sql/` selecting `current_user` and the canary | 200, `root` and the canary token | (covered by the `exec` probe over HTTPS) |

The `exec` probe runs `files/common/vs-crdb-probe` with the image's own
`cockroach sql` client and `curl` against the container's non-loopback
address, with the `COCKROACH_*` environment cleared and without ever reading
the certificates directory, so it holds nothing a network client would not
have.

| step | vulnerable | patched |
| --- | --- | --- |
| `cockroach sql --insecure` as `root`, no credentials | `user=root admin=true` and the canary token | refused, `node is running secure mode, SSL connection required` |
| `root` over TLS, no password, no client certificate | refused by the client, the server does not speak TLS | refused, `password authentication failed for user root` |
| anonymous `GET /_admin/v1/databases` | 200 over HTTP with the database list, nothing on HTTPS | 307 over HTTP, 401 `a valid authentication cookie is required` over HTTPS |
| anonymous `POST /api/v2/sql/` | 200 over HTTP with `root` and the canary token | 307 over HTTP, 401 `invalid session header` over HTTPS |
| `vsadmin` with a wrong password over TLS | (skipped, no password user exists) | refused, `password authentication failed for user vsadmin` |
| `vsadmin` with the configured password over TLS (control) | (skipped) | `user=vsadmin admin=true` and the canary token |
| `vsadmin` with the configured password in clear text | (skipped) | refused, SSL connection required |
| console `POST /login` with a wrong password, then the right one | (skipped) | 401, then 200 and a session cookie |
| `GET /_admin/v1/databases` with that session cookie (control) | (skipped) | 200 with the database list |

The vulnerable probes show what the finding means: an admin SQL session and
the console API with no credentials, over a clear-text connection. They only
read. Nothing is written, and the seeded canary is never changed.

The patched assertions are positive: the server's own protocol error for a
clear-text startup, its own authentication failures for a missing and for a
wrong password, its own 401 answers on the console, and then the same reads
answered for the right password and for a logged-in console session. Those
controls show the node is up, holds the same data and is fully working, so
the refusals are authentication and not a dead or filtered port.

Every byte of the startup and query messages is below 0x80, which is why
they fit a `net` probe. The TLS and password exchanges need a real client,
so they are in the `exec` probe.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:cockroachdb-unauth-exposure` fires on the vulnerable state (3/3)
  and stays silent on the patched one (0/3, both for the `http://` URL, which
  only redirects, and for the `https://` URL). It requires the console title
  and then reads `/_status/nodes`.
- `nuclei:cockroachdb-information-disclosure` (medium) also fires on the
  vulnerable state only (3/3 and 0/3). It reads `/_status/statements`. It is
  not listed in `detected_by`: it describes statement text shown to callers
  who should not see it, and it fires here only as a side effect of the
  whole API being open.
- `nuclei:cockroachdb-detect` (info) fires on the vulnerable state over HTTP
  and on the patched state over HTTPS (3/3 each) and is not listed: it only
  says a DB Console is there.
- The PostgreSQL templates were pointed at the SQL port as well, because
  CockroachDB speaks the PostgreSQL wire protocol. `nuclei:pgsql-default-db`
  and `nuclei:postgres-default-logins` fire on the vulnerable state only
  (3/3 and 0/3), for every user and password they try, because insecure mode
  does not look at credentials at all. They are not listed: there is no
  default or guessable credential here, and a scanner only runs them against
  26257 when told to. `nuclei:pgsql-detect` (info) fires on both states.
  `nuclei:unauth-psql`, `nuclei:pgsql-empty-password` and
  `nuclei:psql-user-enum` are silent on both states (0/3 each).

## Building / running notes
The base is the official multi-arch `cockroachdb/cockroach` image pinned by
its index digest, so the target runs natively on amd64 and arm64. Nothing is
built beyond the overlay layer. The store lives in the container, so every
start is a first start: certificates and the SQL user are generated fresh and
the seed runs again. To refresh the digest:

```bash
docker buildx imagetools inspect cockroachdb/cockroach:v24.2.4
```

Licence: v24.2.4 is distributed under the Business Source License 1.1 and
the CockroachDB Community License (see `/licenses` in the image). It starts
and runs without a licence key, and nothing this target uses is a paid
feature. Later patch releases of the 24.2 line and everything from v24.3 on
ship under the CockroachDB Software License, which asks for a licence key
outside limited non-production use, so the pin deliberately stays on a
release from before that change. Do not bump it across that line without
reading the licence that ships in the new image.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
