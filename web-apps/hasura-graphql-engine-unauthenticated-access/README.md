# hasura-graphql-engine-unauthenticated-access

> Config-axis target: the same official `hasura/graphql-engine` Community
> image and PostgreSQL sidecar in both states, toggled by whether
> `HASURA_GRAPHQL_ADMIN_SECRET` is set.

## Design
Not a version bug. A graphql-engine that starts without an admin secret logs
`WARNING: No admin secret provided` and then treats every request as the
`admin` role. The GraphQL API, the metadata API and the schema API
(`run_sql`) are all open, so the HTTP port is the only barrier in front of
the database account the engine connects with.

- `vulnerable` sets no admin secret. This is what the quickstart compose
  file gives when its commented `HASURA_GRAPHQL_ADMIN_SECRET` line is left
  commented.
- `patched` sets `HASURA_GRAPHQL_ADMIN_SECRET` to a long random fake value
  that is in no wordlist.

Nothing else differs: same image (the `-ce` tag, the open source Community
edition, `server_type` `ce`), same `HASURA_GRAPHQL_DATABASE_URL`, same
sidecar (`postgres:16-alpine`, a long random fake `postgres` password),
console enabled and telemetry off in both states, same seeded data.

A `seed` step runs `files/common/vs-seed.sh` in the target container with the
image's `curl`. It waits for `/healthz`, creates `public.vs_marker` with one
row whose `token` column is `vs-canary-4e8b17d2c9a3` through `run_sql`, and
tracks the table with `pg_track_table`. On the patched state the script
sends the admin secret it reads from the container's environment; both
statements are idempotent.

## Verification
All probes are HTTP requests from outside the container, none of them carries
credentials unless the table says so.

| probe | vulnerable (no secret) | patched (secret set) |
| --- | --- | --- |
| `POST /v1/graphql`, query `vs_marker(where: {id: {_eq: 1}}) { id token }` | 200, exactly the marker row | 200, GraphQL error `access-denied`, no marker |
| `POST /v2/query`, `run_sql` with `read_only: true`, `SELECT token, current_user FROM public.vs_marker WHERE id = 1` | 200, `TuplesOk` with the marker and `postgres` | 401 `access-denied`, no marker |
| `POST /v1/metadata`, `export_metadata` | 200, the metadata listing the tracked `vs_marker` table | 401 `access-denied`, no table name |
| `POST /v2/query` with a wrong `x-hasura-admin-secret` | (not sent) | 401 `access-denied`, no marker |
| `POST /v1/graphql` with the configured secret | (not sent) | 200, exactly the marker row |
| `POST /v2/query` with the configured secret | (not sent) | 200, `TuplesOk` with the marker and `postgres` |

On the vulnerable state a client that sent no credentials gets the marker
value, which is not part of the request, through the GraphQL API and through
raw SQL, and the SQL answer names the session's database account
(`postgres`, the sidecar's superuser). `/v1/graphql` reports errors with
status 200 by design, so the patched GraphQL probe asserts the
`access-denied` code and the absence of the marker instead of a status. The
credentialed controls show that the patched instance is up, reaches the same
database and returns the same row once the secret is supplied, so the refusal
is the authentication and not a broken instance or a missing table.

The probes only read. Each SQL statement is a single `SELECT` sent with
`read_only: true`, which the engine runs in a read-only transaction;
`export_metadata` does not change the metadata. Nothing is written, tracked
or dropped by a probe.

## Detection
`detection: scanner`. Run with nuclei v3.11.1 (nuclei-templates v10.5.4)
against both states, three times each (2026-12-25):

- `nuclei:hasura-graphql-psql-exec` (critical) fires on vulnerable (3/3) and
  is silent on patched (0/3). It sends one `run_sql` bulk request to
  `/v2/query` that reads `/etc/passwd` of the database host with
  `pg_read_file`; the patched state answers 401.
- `nuclei:hasura-graphql-ssrf` (high) fires on vulnerable (3/3) and is silent
  on patched (0/3). It asks `/v1/query` to add a remote schema that points at
  an out-of-band host, so it only fires where the target has outbound
  internet access; it is not listed in `detected_by` for that reason. The
  remote schema is rejected and the metadata was unchanged after the runs.
- `nuclei:hasura-panel` (info) reports the console on both states (3/3
  each), as a panel detection should: `/console` serves the console shell
  with or without an admin secret, and the console then asks for the secret.
- `nuclei:graphql-hasura-detect` (info) is silent on both states (0/3 each).
  It posts to `/graphql`, `/api/graphql`, `/query` and `/`, while the engine
  serves GraphQL at `/v1/graphql`, and it expects the field name in double
  quotes where this release answers `field 'aa' not found in type:
  'query_root'`.

## Building / running notes
The base is the official `hasura/graphql-engine:v2.50.12-ce` image
(multi-arch) pinned by its index digest; `postgres:16-alpine` is multi-arch
too. Nothing is built beyond the overlay layer.

graphql-engine exits when its database does not answer at start, and the
sidecar needs a few seconds to initialise, so the service `command` waits
until the image's `psql` can connect and then starts the image's own
`"${HGE_BINARY}" serve`. The readiness check requests `/healthz`, which
answers without credentials in both states. To refresh the digests:

```bash
docker buildx imagetools inspect hasura/graphql-engine:v2.50.12-ce
docker buildx imagetools inspect postgres:16-alpine
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
