# apache-couchdb-unauthenticated-access

> Config-axis target: the same official `couchdb` 2.3.1 image in both states,
> toggled by whether a server admin is defined and `require_valid_user` is
> set.

## Design
Not a version bug. Up to the 2.x line CouchDB starts with an empty `[admins]`
section, and while that section is empty every request is treated as coming
from a server administrator ("admin party"). The official image listens on
every interface, so a container started with no settings answers any client
on 5984 as an administrator: all databases and documents, database creation
and deletion, and the node configuration under `/_node/<name>/_config`, which
is also where admin accounts are written.

- `vulnerable` is the image exactly as published, with no environment set.
  Its entrypoint prints the "Admin Party mode" warning and starts anyway.
- `patched` sets `COUCHDB_USER` / `COUCHDB_PASSWORD` (`admin` / a long random
  fake password that is in no scanner wordlist), which the image's entrypoint
  writes into `[admins]`, and overlays
  `files/patched/10-vs-require-valid-user.ini` with
  `[chttpd] require_valid_user = true`. Both parts are needed: an admin alone
  ends the admin party, but 2.x still lets anonymous clients list the
  databases and read any database that has no security object of its own.

The image, the listen address, the port and the stored data are the same in
both states. A `seed` step runs `files/common/vs-seed.sh` with the image's
own `curl` over loopback (with the admin account on the patched state). It
waits for the server, creates the system databases `_users`, `_replicator`
and `_global_changes` (the documented single-node setup step, which the image
does not do by itself) and the database `vsdemo` with one document `canary`,
and waits until CouchDB has installed `_design/_auth` in `_users`.

This target is separate from the `apache-couchdb-*-cve-*` targets. Those
define a server admin in both states and differ by the release; this one
keeps the release and differs by whether anonymous clients are administrators.

## Verification
All probes are HTTP requests to 5984 from outside the container. The node
name of the image is `nonode@nohost`.

| request | vulnerable (no admin) | patched (admin + `require_valid_user`) |
| --- | --- | --- |
| `GET /` | 200, `"version":"2.3.1"` | 401 `Authentication required.`, `Server: CouchDB/2.3.1` |
| `GET /_session` | 200, `"userCtx":{"name":null,"roles":["_admin"]}` | 401 |
| `GET /_all_dbs` | 200, the list with `vsdemo` | 401, no `vsdemo` |
| `GET /vsdemo/canary` | 200, the canary token | 401, no token |
| `GET /_node/nonode@nohost/_config/admins` | 200 `{}` | 401 |
| `GET /_node/nonode@nohost/_config` | 200, the whole configuration | 401 |
| `PUT /vsprobe` | 201 | 401 |
| `PUT` one document | 201 (into `vsprobe`), then read back as `1337` | 401 (aimed at `vsdemo`) |
| `DELETE /vsprobe` | 200 | (not sent) |
| `PUT /_node/nonode@nohost/_config/vsprobe/marker` = `"1"` | 200, then read back, deleted and read as `{}` | 401 |
| `GET /_all_dbs` again | `vsdemo`, no `vsprobe` | (see control) |
| canary read with `admin` and a wrong password (control) | (not sent) | 401 `Name or password is incorrect.` |
| `/`, `/_session`, `/_all_dbs`, canary, `/vsdemo/_all_docs`, `_config/admins`, `_config/vsprobe` with the password (control) | (not sent) | 200: version, `"name":"admin"`, `vsdemo` and no `vsprobe`, the token, one row, one hashed admin, `{}` |

The vulnerable probes show what the finding means. The anonymous session
carries the `_admin` role and the `[admins]` section is empty, which is the
admin party itself; the stored data is readable; databases and documents can
be written; and the node configuration can be changed. The configuration
write stands in for creating an admin account, which is a write to the
`admins` section of the same endpoint: the probe sets a key in a section of
its own (`vsprobe`) that CouchDB does not read, so no account is created and
no behaviour changes.

The probes are benign. The probe database and the marker key are removed
again in the same run and the following reads show they are gone; the seeded
canary is only read. One trace remains: CouchDB persists configuration
changes to `local.d/docker.ini`, and deleting a key leaves an empty
`marker =` line under `[vsprobe]` in that file inside the container. The API
reports the section as empty and the file goes away with the container.

The patched assertions are positive: CouchDB's own 401 body for each
anonymous request, a different 401 body for a wrong password, and then the
same reads answered with the password. That control shows the server is up
and holds the same data, so the refusal is the authentication and not a dead
or filtered port. The database list without `vsprobe`, `vsdemo` holding one
document, the empty `vsprobe` section and `[admins]` holding exactly the one
hashed account show that none of the refused requests landed.

## Detection
Run with nuclei v3.11.1 (nuclei-templates v10.5.4) against both states,
three times each (2026-12-25):

- `nuclei:couchdb-adminparty` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It reads `/_users/_all_docs` without
  credentials and matches the CouchDB `Server` header together with
  `total_rows` and `offset` in the body. It depends on the `_users` database
  existing, which is why the seed creates it; the patched server answers the
  request with 401.
- `nuclei:couchdb-exposure` (info) fires on the vulnerable state (3/3) and is
  silent on the patched one (0/3): it matches a 200 on `/_all_dbs` with the
  CouchDB `Server` header. It is a panel detection that would also fire on a
  server with an admin and no `require_valid_user`, so it is not listed in
  `detected_by`.
- `nuclei:couchdb-detect` (info) reports version 2.3.1 on the vulnerable
  state (3/3) and nothing on the patched one (0/3), where `/` needs a login.
- `nuclei:apache-couchdb-unauth` is silent on both states (0/3 each): it
  requests `/_config`, the 1.x path, which the 2.x clustered port answers
  with 404, and it matches section names of the 1.x configuration.
- `nuclei:couchdb-fauxton` is silent on both states (0/3 each): it looks for
  the Fauxton title on `/`, and this release serves Fauxton under `/_utils/`.
- `nuclei:couchdb-default-login` is silent on both states (0/3 each).

## Building / running notes
The base is the official `couchdb:2.3.1` image (amd64 and arm64) pinned by
its index digest. Nothing is built beyond the overlay layer. The image's
entrypoint starts as root and drops to the `couchdb` user with `gosu`, which
works under the default capability set.

The readiness check is a TCP connect to 5984 because every HTTP path,
`/_up` included, answers 401 on the patched state; the seed script then
waits until CouchDB answers `/` before it writes anything. On the patched
state the log repeats a `database_does_not_exist` notice for `_users` until
the seed has created it. To refresh the digest:

```bash
docker buildx imagetools inspect couchdb:2.3.1
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
