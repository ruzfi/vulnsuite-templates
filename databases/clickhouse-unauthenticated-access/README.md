# clickhouse-unauthenticated-access

> Config-axis target: the same official `clickhouse/clickhouse-server` image
> in both states, with one overlaid `users.d` file that differs by the
> password of the `default` user.

## Design
Not a version bug. ClickHouse ships a `default` user with an empty password
that is allowed from any address (`::/0`) in `users.xml`, and the image's
`config.d/docker_related_config.xml` makes the server listen on every
interface. For years that was what a container started with no settings
served to the network.

The pinned image no longer does that on its own. Checked live: started with
no settings, its entrypoint prints `neither CLICKHOUSE_USER nor
CLICKHOUSE_PASSWORD is set, disabling network access for user 'default'` and
writes `users.d/default-user.xml`, which narrows `default` to `::1` and
`127.0.0.1`; a query from another host is then refused. The entrypoint leaves
the user alone when `CLICKHOUSE_SKIP_USER_SETUP=1` is set or when a mounted
file already changes `users.default`. So the vulnerable state here is not the
image default: it is the explicit override an operator writes to get the old
behaviour back, in the documented `users.d` directory.

Both states overlay `/etc/clickhouse-server/users.d/vs-default-user.xml`:

- `files/vulnerable/vs-default-user.xml`: `default` with an empty `password`
  and `networks` replaced by `::/0`. Any client is `default`, which holds
  every grant on a fresh server (all tables, `SOURCES` for `url()` and
  `file()`, user management).
- `files/patched/vs-default-user.xml`: the same file with the empty
  `password` removed and a `password_sha256_hex` in its place. The network
  list, the listen addresses, the ports and the grants are the same, so the
  only difference is that a client has to present the password. The password
  is a long random string that is not in any scanner wordlist.

Because the override changes `users.default`, the entrypoint keeps its hands
off in both states and writes no `default-user.xml` of its own.

A `seed` step runs `files/common/vs-seed.sql` with the image's own
`clickhouse-client` over loopback (with the password on the patched state).
It creates `vsdemo.canary` with one row and writes one line to
`vs-note.txt` in `user_files`, so both states hold the same data. The
entrypoint drops to the `clickhouse` user before starting the server, as it
does in a stock deployment.

## Verification
HTTP probes go to 8123 from outside the container; the native protocol is
exercised by `files/common/vs-ch-probe` with the image's own
`clickhouse-client` on 9000.

| request | vulnerable (empty password) | patched (password set) |
| --- | --- | --- |
| `GET /ping` (control) | 200 `Ok.` | 200 `Ok.` |
| `SELECT currentUser(), version()` | 200, `default` and the version | 401, exception code 194 `REQUIRED_PASSWORD`, `WWW-Authenticate: Basic` |
| `SELECT token FROM vsdemo.canary` | 200, the canary token | 401, code 194, no token |
| `SELECT ... FROM url('http://127.0.0.1:8123/ping', ...)` | 200 `Ok.` | 401, code 194 |
| `SELECT ... FROM file('vs-note.txt', ...)` | 200, the seeded note | 401, code 194, no note |
| `POST` `CREATE TABLE default.vsprobe`, `INSERT ... (1337)` | 200, 200 | 401, code 194 (create only) |
| `SELECT value FROM default.vsprobe`, `POST` `DROP TABLE`, `EXISTS TABLE` | `1337`, 200, `0` | (see control) |
| canary query with `default` and a wrong password (control) | (not sent) | 401, code 194 |
| version, canary, `url()` and `EXISTS TABLE default.vsprobe` with the password (control) | (not sent) | 200: the version, the token, `Ok.`, `0` |
| native 9000, no password | the canary token | error code 516 `AUTHENTICATION_FAILED` |
| native 9000, wrong password, then the password (control) | (skipped, no password exists) | error code 516, then the canary token |

The vulnerable probes show what the finding means: stored data is readable
and writable with no credentials, and the table functions that turn a SQL
session into file reads and outbound requests answer too. The `url()` call
only fetches the server's own `/ping` over loopback and the `file()` call
only reads the seeded note, so nothing leaves the container and nothing
outside `user_files` is touched. The write is one `Memory` table, dropped
again in the same run; the seeded canary is only read.

The patched assertions are positive: ClickHouse's own authentication error
for each request (HTTP 401 with exception code 194 on the HTTP interface,
which answers 194 for a missing and for a wrong password alike; code 516 on
the native protocol), and then the same reads answered with the password.
That control shows the server is up, holds the same data and still offers
`url()`, so the refusal is the password and not a dead or filtered port.
`EXISTS TABLE` returning `0` shows the unauthenticated `CREATE` did not land.

The native probe is an `exec` probe because the native hello packet carries
bytes above 0x7f, which a YAML string step cannot carry verbatim. It connects
to the container's non-loopback address. That path would not tell a network
restriction apart (ClickHouse treats the host's own addresses as local once a
loopback address is in the `networks` list), which is one reason the patched
state is the password and not the localhost-only list.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:clickhouse-unauth-api` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It requests
  `/?query=SHOW%20DATABASES` on the HTTP port and looks for `default` and
  `system` in a tab-separated 200 answer; the patched server answers 401.
- `nuclei:clickhouse-unauth` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends a native hello for user `default`
  with an empty password to port 9000 and looks for `ClickHouse` and `UTC` in
  the first 100 bytes of the reply (the server hello carries the name and the
  time zone); the patched server answers with an exception packet instead.
  Its port is fixed in the template, so with `-expose host` give it the
  published native port as `host:port`.

## Building / running notes
The base is the official multi-arch `clickhouse/clickhouse-server` image
pinned by its index digest, so the target runs natively on amd64 and arm64.
Nothing is built beyond the overlay layer. Port 8123 is the primary port and
9000 is published as a secondary one. To refresh the digest:

```bash
docker buildx imagetools inspect clickhouse/clickhouse-server:26.8.75.5
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
