# milvus-unauthenticated-access

> Config-axis target: the same official `milvusdb/milvus` 2.6 standalone image
> in both states, toggled by `common.security.authorizationEnabled` (off, the
> shipped default, against on with a random root password).

## Design
Not a version bug. Milvus ships with `common.security.authorizationEnabled:
false`, and in that mode the proxy does not look at credentials at all: a
request with no `Authorization` header, with the default `root:Milvus` or
with a wrong password is served the same way. The proxy listens on every
interface and serves the RESTful API and gRPC on one port, so a standalone
container started as the install guide shows hands the whole database to any
client that reaches 19530: collections can be listed, described, read,
searched, created and dropped, and the user accounts can be listed.

- `vulnerable` sets nothing: authorization stays off.
- `patched` sets `COMMON_SECURITY_AUTHORIZATIONENABLED=true` and
  `COMMON_SECURITY_DEFAULTROOTPASSWORD` to a long random fake password that
  is in no scanner wordlist. Both are the environment form of keys in
  `milvus.yaml` (`common.security.authorizationEnabled`,
  `common.security.defaultRootPassword`). Turning authorization on alone
  would leave the built-in `root` user on its documented default password
  `Milvus`, which is a finding of its own, so the password is set at first
  start as well.

The image, the command, the listen address, the port, the remaining settings
and the stored data are the same in both states. Both run `milvus run
standalone` with the embedded etcd (`ETCD_USE_EMBED=true`) and local file
storage (`COMMON_STORAGETYPE=local`), the setup of the official
`standalone_embed.sh`, so there is no etcd or object-store sidecar. A `seed`
step runs `files/common/vs-seed.sh` with the image's own `curl` over
loopback (with the root password on the patched state): it creates the
collection `vs_canary` and one entity with id 1 that carries a canary token.

A current release is used so that the patched state has no known way around
its authentication.

## Verification
All probes are sent to 19530 from outside the container. The HTTP ones are
`POST` requests under `/v2/vectordb` with a JSON body; reads ask for
`consistencyLevel: Strong` so that they see the write made one probe earlier.

| request | vulnerable (authorization off) | patched (authorization on) |
| --- | --- | --- |
| `/collections/list` | 200, `["vs_canary"]`, no `WWW-Authenticate` | 401 `{"code":1800,"message":"user hasn't authenticated"}`, no `vs_canary` |
| `/collections/describe` `vs_canary` | 200, schema, `LoadStateLoaded` | 401 |
| `/entities/get` id 1 of `vs_canary` | 200, the canary token | 401, no token |
| `/entities/search` nearest to the canary vector | 200, id 1 with the token | 401, no token |
| gRPC `MilvusService/ShowCollections`, no credentials | `vs_canary`, `grpc-status` 0 | `grpc-status` 16 (unauthenticated), no `vs_canary` |
| `/users/list` | 200, `["root"]` | 401 |
| `/collections/create` `vs_probe` | 200, code 0 | 401 |
| `/entities/insert` one entity, id 7, `value` 1337, in `vs_probe` | 200, `insertCount` 1 | 401 |
| `/entities/query` `count(*)`, `/entities/get` id 7 of `vs_probe` | 1, `value` 1337 | (not sent) |
| `/entities/delete` id 7, then `/entities/get` id 7 | `deleteCount` 1, then empty | `delete` of id 7 in `vs_canary` (does not exist): 401 |
| `/collections/drop` `vs_probe`, then `/collections/has` | code 0, `"has":false` | `drop` of `vs_probe` (does not exist): 401 |
| `/collections/list`, `count(*)` of `vs_canary` again | `vs_canary` only, 1 | (see control) |
| `/collections/list` as `root:Milvus` and with a wrong password (control) | (not sent) | 401 for both |
| `/collections/list`, `describe`, `get`, `search`, `count(*)` as `root` with the password (control) | (not sent) | 200: `vs_canary` and no `vs_probe`, loaded, the token, the token, 1 |
| gRPC `ShowCollections` as `root` with the password (control) | (not sent) | `vs_canary`, `grpc-status` 0 |

The gRPC probes are `net` probes: one hand-written HTTP/2 exchange (client
preface, an empty `SETTINGS` frame, a `HEADERS` frame with uncompressed
literal headers, and a `DATA` frame holding an empty `ShowCollectionsRequest`)
that calls `/milvus.proto.milvus.MilvusService/ShowCollections`. The reply is
matched on the collection name in the protobuf message and on the trailing
`grpc-status` value, which the server sends as a plain literal. The
authenticated control adds an `authorization` header (base64 of
`root:<password>`, the form the SDKs send) in a `CONTINUATION` frame.

The vulnerable probes show what the finding means: the stored data is
readable over REST and gRPC, the accounts can be listed, and collections and
entities can be created and removed. The writes are one probe collection
with one entity, dropped again in the same run, and the last two probes show
that the canary collection with its single entity is all that is left; the
canary itself is only read.

The patched assertions are positive: the server's own 401 body for each
anonymous request and its gRPC status 16, the same refusal for the default
`root:Milvus` and for a wrong password, and then the same reads answered
with the configured password over REST and gRPC. That control shows the
server is up and holds the same data, so the refusal is the authentication
and not a dead or filtered port. The entity count of 1 and the collection
list without `vs_probe` show that none of the refused requests landed. The
refused delete and drop name an entity and a collection that do not exist,
so they would not touch the canary even on a server that accepted them.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25). No stock template reports either state:

- `nuclei:milvus-detect` (info) is silent on both states (0/3 each). It
  looks for a `Server: Milvus/<version>` header or a Milvus page title on
  `/`, `/healthz` and port 9091; the proxy on 19530 answers those paths with
  a plain 404 and no such header.
- `nuclei:CVE-2026-26190` is silent on both states (0/3 each): it targets
  the `/expr` endpoint of the management port, which this release does not
  serve (404) and which the target does not publish.
- A sweep with `-tags milvus` reports nothing else.

What tells the states apart is `POST /v2/vectordb/collections/list` with the
body `{}` and no credentials: 200 with `"code":0` and the collection names
on vulnerable, 401 with `"code":1800` on patched.

## Building / running notes
The base is the official multi-arch `milvusdb/milvus` image (amd64 and
arm64) pinned by its index digest. Nothing is built beyond the overlay
layer. The server runs as root inside the container, as the image ships it,
which works under the default capability set. Data is kept in the
container's own `/var/lib/milvus` directory, so every start is a first start
and the seed runs again. The embedded etcd listens on loopback only.

Only 19530 is published. The management port 9091 (`/healthz`, `/metrics`
and the built-in web UI, none of which ask for credentials in either state)
and the internal component ports are not, and are out of scope here. The
proxy has no path on 19530 that answers 200 without credentials in both
states, so the readiness check is a TCP check and the seed script waits for
`/healthz` on 9091 over loopback and for the API to answer before it writes.
To refresh the digest:

```bash
docker buildx imagetools inspect milvusdb/milvus:v2.6.28
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
