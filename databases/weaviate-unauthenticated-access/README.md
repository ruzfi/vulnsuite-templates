# weaviate-unauthenticated-access

> Config-axis target: the same official `weaviate` 1.41 image in both states,
> toggled by whether the server accepts anonymous requests
> (`AUTHENTICATION_ANONYMOUS_ACCESS_ENABLED=true` against API key
> authentication).

## Design
Not a version bug. Weaviate treats a request without credentials as an
anonymous user, and with `AUTHENTICATION_ANONYMOUS_ACCESS_ENABLED=true` (the
line the quick-start compose file carries, and also what the server falls
back to when no authentication scheme is configured at all) that user may do
everything: read the schema, the objects and the cluster metadata, and
create, change and delete collections and objects over REST and GraphQL.
The image listens on every interface, so such a container hands the
whole database to any client that reaches 8080.

- `vulnerable` sets `AUTHENTICATION_ANONYMOUS_ACCESS_ENABLED=true`.
- `patched` sets it to `false` and turns on API key authentication with one
  long random fake key (`AUTHENTICATION_APIKEY_ENABLED`,
  `AUTHENTICATION_APIKEY_ALLOWED_KEYS`, `AUTHENTICATION_APIKEY_USERS`). The
  server needs at least one scheme once anonymous access is off, and a
  static key is the smallest one.

The image, the listen address, the port, the remaining settings and the
stored data are the same in both states. A `seed` step runs
`files/common/vs-seed.sh` with the image's own busybox `wget` over loopback
(with the API key on the patched state): it creates the collection
`VsCanary` and one object with a fixed id.

A current release is used so that the patched state has no known way around
its authentication. No vectorizer module is enabled, so the target makes no
outbound calls.

## Verification
All probes are HTTP requests to 8080 from outside the container.

| request | vulnerable (anonymous on) | patched (API key) |
| --- | --- | --- |
| `GET /v1/meta` | 200, version 1.41.3, no `WWW-Authenticate` | 401 `anonymous access not enabled. Please authenticate through one of the available methods: [API-keys]`, no version |
| `GET /v1/nodes` | 200, node `node1`, `HEALTHY` | 401 |
| `GET /v1/schema` | 200, `VsCanary` | 401, no `VsCanary` |
| `GET /v1/objects/VsCanary/<id>` | 200, the canary token | 401, no token |
| `POST /v1/graphql`, `Get { VsCanary { source token } }` | 200, the canary token | 401, no token |
| `POST /v1/schema`, collection `VsProbe` | 200 | 401 |
| `POST /v1/objects`, one object with `value` 1337 in `VsProbe` | 200 | aimed at `VsCanary`: 401 |
| GraphQL `Aggregate` over `VsProbe` | 200, count 1, sum 1337 | (not sent) |
| `DELETE` the probe object, read it again, `DELETE /v1/schema/VsProbe` | 204, 404, 200 | `DELETE` of an id that does not exist in `VsCanary`: 401 |
| `GET /v1/schema` again, GraphQL `Aggregate` over `VsCanary` | `VsCanary` only, count 1 | (see control) |
| `GET /v1/schema` with a wrong key (control) | (not sent) | 401 `unauthorized: invalid api key` |
| `/v1/users/own-info`, `/v1/meta`, `/v1/schema`, the canary object, both GraphQL queries with the key (control) | (not sent) | 200: user `vs-admin`, version 1.41.3, `VsCanary` and no `VsProbe`, the token, the token, count 1 |

The vulnerable probes show what the finding means: the stored data is
readable over REST and GraphQL, and collections and objects can be created
and deleted. The writes are one probe collection with one object, deleted
again in the same run, and the last two probes show that the canary
collection with its single object is all that is left; the canary itself is
only read.

The patched assertions are positive: Weaviate's own 401 body for each
anonymous request, its own refusal for a wrong key, and then the same reads
answered with the key. That control shows the server is up and holds the
same data, so the refusal is the authentication and not a dead or filtered
port. The object count of one and the schema without `VsProbe` show that
none of the refused requests landed. The refused write and delete name an id
that does not exist, so they would not touch the canary even on a server
that accepted them.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25). No stock template tells the two states apart:

- `nuclei:weaviate-exposure` (low) fires on both states (3/3 each). It
  matches the link index at `/v1/`, which the server sends without
  credentials even when anonymous access is off, so it reports an instance
  that refuses every data request with 401.
- `nuclei:weaviate-console-detect` is silent on both states (0/3 each): it
  looks for the separate Weaviate Console web application.
- A sweep with `-tags weaviate` reports nothing else.

A template that also requests `/v1/schema` and requires 200 with the
`classes` list fires on vulnerable (3/3) and stays silent on patched (0/3).

## Building / running notes
The base is the official multi-arch `semitechnologies/weaviate` image (amd64
and arm64) pinned by its index digest. Nothing is built beyond the overlay
layer. The server runs as root inside the container, as the image ships it,
which works under the default capability set.

The readiness check is `/v1/.well-known/ready`, which answers 200 without
credentials in both states, as do `/v1/.well-known/live` and the link index
at `/v1/`. The store lives in the container, so every start is a first start
and the seed runs again. The gRPC port (50051) is not published and not
probed. To refresh the digest:

```bash
docker buildx imagetools inspect semitechnologies/weaviate:1.41.3
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
