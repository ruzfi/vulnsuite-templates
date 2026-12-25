# arangodb-unauthenticated-access

> Config-axis target: the same official `arangodb` 3.12 image in both states,
> toggled by whether the server runs with authentication (`ARANGO_NO_AUTH=1`
> against `ARANGO_ROOT_PASSWORD`).

## Design
Not a version bug. ArangoDB has one switch, `--server.authentication`, and
with it off every request is handled as the `root` user with no credentials
asked for. The official image refuses to initialise unless one of
`ARANGO_ROOT_PASSWORD`, `ARANGO_RANDOM_ROOT_PASSWORD` or `ARANGO_NO_AUTH` is
set, and `ARANGO_NO_AUTH=1` (the form many quick-start compose files use)
makes its entrypoint start `arangod` with `--server.authentication=false`.
The image listens on every interface, so such a container answers any client
on 8529 as root: every database and document, AQL through `/_api/cursor`,
database and user management, and the web interface without a login form.

- `vulnerable` sets `ARANGO_NO_AUTH=1`.
- `patched` sets `ARANGO_ROOT_PASSWORD` instead (`root` / a long random fake
  password that is in no scanner wordlist). The entrypoint then initialises
  the root account with that password and starts `arangod` with
  `--server.authentication=true`.

The image, the listen address, the port and the stored data are the same in
both states. A `seed` step runs `files/common/vs-seed.sh` with the image's
own `arangosh` over loopback (with the root password on the patched state):
it creates the database `vsdemo`, the collection `canary` and one document
with the key `marker`.

The base is the image Docker Hub publishes as `arangodb`, which is the
Community Edition and needs no license key. Since 3.12.5 that edition is
built from the same source as the Enterprise Edition, so the server reports
`"license":"enterprise"` in `/_api/version`; the 100 GiB dataset limit shown
by `/_admin/license` is the Community one. A current 3.12 release is used so
that the patched state has no known way around its authentication.

## Verification
All probes are HTTP requests to 8529 from outside the container.

| request | vulnerable (auth off) | patched (auth on) |
| --- | --- | --- |
| `GET /_api/version` | 200, version 3.12.15, no `WWW-Authenticate` | 401 `User not authenticated`, `WWW-Authenticate` with realm `ArangoDB` |
| `GET /_admin/aardvark/config.js` (control) | 200, `"authenticationEnabled":false` | 200, `"authenticationEnabled":true` |
| `GET /_api/database` | 200, `["_system","vsdemo"]` | 401, no `vsdemo` |
| `GET /_api/user/root` | 200, the root account | 401 |
| `GET /_db/vsdemo/_api/document/canary/marker` | 200, the canary token | 401, no token |
| `POST /_db/vsdemo/_api/cursor`, AQL reading the marker and `CURRENT_USER()` | 201, the token, user `null` | 401, no token |
| `POST /_api/database` `{"name":"vsprobe"}` | 201 | 401 |
| create collection `probe`, AQL `INSERT` of `1337`, read back, `DELETE /_api/database/vsprobe` | 200, 201 `[1337]`, 200, 200 | AQL `INSERT` aimed at `canary`: 401 |
| `GET /_api/database` again | `vsdemo`, no `vsprobe` | (see control) |
| marker read with `root` and a wrong password (control) | (not sent) | 401 |
| `/_api/version`, `/_api/database`, marker read, the marker AQL query and `RETURN LENGTH(canary)` with the password (control) | (not sent) | 200/201: version, `vsdemo` and no `vsprobe`, the token, the token with user `root`, `[1]` |

The vulnerable probes show what the finding means: the stored data is
readable directly and through AQL, the query runs with no user attached
(`CURRENT_USER()` is `null`, which is how ArangoDB reports a request when
authentication is off), the user list is readable and a database can be
created, which only root may do. The writes are one probe database with one
collection and one document, dropped again in the same run, and the last
probe shows it is gone; the seeded marker is only read.

The patched assertions are positive: ArangoDB's own 401 body and challenge
for each anonymous request, the same refusal for a wrong password, and then
the same reads answered with the password. That control shows the server is
up and holds the same data, so the refusal is the authentication and not a
dead or filtered port. The database list without `vsprobe` and `canary`
holding exactly one document show that none of the refused requests landed.
`/_admin/aardvark/config.js` is served without a login in both states by
design (the web interface reads it to decide whether to show the login form)
and reports the setting itself.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 (nuclei-templates v10.5.4)
against both states, three times each (2026-12-25). No stock template checks
for ArangoDB running without authentication:

- `nuclei:arangodb-web-interface` (info) fires on both states (3/3 each): it
  matches the title of `/_db/_system/_admin/aardvark/index.html`, which the
  server sends with or without authentication, so it does not tell the
  states apart.
- `nuclei:arangodb-auth-bypass` is silent on both states (0/3 each). It
  tests a different issue, an encoded-path bypass of enabled authentication
  in older releases: its first request must be refused with 401, which never
  happens on the vulnerable state, and the patched release refuses the
  encoded request as well.
- A sweep with `-tags arangodb` reports nothing else.

## Building / running notes
The base is the official multi-arch `arangodb` image (amd64 and arm64)
pinned by its index digest. Nothing is built beyond the overlay layer.
`arangod` runs as root inside the container, as the image ships it, which
works under the default capability set.

The readiness check is `/_admin/server/availability`, which answers 200
without credentials in both states. On first start the entrypoint runs a
temporary `arangod` on localhost port 8999 to initialise the data directory
before the real server binds 8529. To refresh the digest:

```bash
docker buildx imagetools inspect arangodb:3.12.15
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
