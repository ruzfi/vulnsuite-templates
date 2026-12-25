# chromadb-unauthenticated-access

> Config-axis target: the same official `chromadb/chroma` 0.6.3 image in both
> states, toggled by whether the server is given an authentication provider
> (`CHROMA_SERVER_AUTHN_PROVIDER` and `CHROMA_SERVER_AUTHN_CREDENTIALS`).

## Design
Not a version bug. A Chroma server has no authentication unless the operator
configures a provider, and the official image listens on every interface, so
a container started with no settings answers any client on 8000 with full
access: tenants, databases and collections can be listed, created and
deleted, and the records in them (documents, metadata, embeddings) can be
read, queried, added and deleted.

- `vulnerable` is the image exactly as published, with no environment set.
- `patched` sets `CHROMA_SERVER_AUTHN_PROVIDER` to the server's built-in
  static token provider
  (`chromadb.auth.token_authn.TokenAuthenticationServerProvider`) and
  `CHROMA_SERVER_AUTHN_CREDENTIALS` to a long random fake token that is in no
  scanner wordlist. Clients then have to send `Authorization: Bearer <token>`.

The image, the listen address, the port and the stored data are the same in
both states. A `seed` step runs `files/common/vs-seed.py` with the image's
own Python over loopback (with the token on the patched state): it creates
the collection `vsdemo`, whose metadata carries one canary token, and one
record `marker` whose document is a second canary.

The release is pinned on purpose. 0.6.3 is the last release whose server is
the Python one that ships the built-in token and basic providers. The 1.x
server does not have them (authentication there is done by a proxy in front
of the server), so on 1.x a patched state could not be the same image with a
setting changed. The finding itself, a server reachable with no
authentication, is the default on 1.x as well.

## Verification
The collection-level probes are HTTP requests to 8000 from outside the
container. `<db>` stands for
`/api/v2/tenants/default_tenant/databases/default_database`.

| request | vulnerable (no provider) | patched (token provider) |
| --- | --- | --- |
| `GET /api/v2/version` (control) | 200, `"0.6.3"` | 200, `"0.6.3"` |
| `GET /api/v2/auth/identity` | 200, empty user, `default_tenant` | 403 `AuthError` |
| `GET <db>/collections` | 200, `vsdemo` with the canary token | 403, no `vsdemo` |
| `GET <db>/collections/vsdemo` | (covered by the record probe) | 403, no token |
| `GET <db>/collections_count` | 200, `1` | 403 |
| `POST <db>/collections` `{"name":"vsprobe",...}` | 200, the new collection | 403 |
| record probe (below) | reads, queries, writes and deletes records | every anonymous request refused |
| `DELETE <db>/collections/vsprobe` | 200 | 403 |
| `GET <db>/collections`, `collections_count` again | `vsdemo` only, `1` | (see control) |
| `GET <db>/collections` with a wrong token (control) | (not sent) | 403 |
| identity, `collections`, `collections_count` with the token (control) | (not sent) | 200: an identity for every tenant, `vsdemo` with the canary and no `vsprobe`, `1` |

Records are addressed by the collection's id, a random UUID the server
assigns at creation, so those requests cannot be written into the contract
as fixed paths. They are sent by `files/common/vs-records-probe.py`, an
`exec` probe that runs in the container and talks to the same HTTP API over
loopback. The server's authentication does not depend on the client address,
so the result is the same as from outside. It prints one line per step:

- `vulnerable` (no argument, no credentials on any request): resolves
  `vsdemo` by name, reads the `marker` record and gets the canary document,
  finds the same record with a nearest-neighbour query, adds one record to
  the `vsprobe` collection the HTTP probe just created (201, count 1, read
  back), and deletes it again (200, count 0).
- `patched` (the token as argument): the same anonymous resolve, read,
  query, add and delete are each refused with 403 `AuthError`, a read with a
  wrong token is refused the same way, and the read with the token returns
  the canary document with a record count of 1.

The vulnerable probes show what the finding means: stored collections and
records are readable, new ones can be written and existing ones deleted, all
without credentials. The writes are one probe collection with one record,
both removed again in the same run, and the last two probes show they are
gone; the seeded collection is only read.

The patched assertions are positive: the server's own 403 body for each
anonymous request, the same refusal for a wrong token, and then the same
reads answered with the token. That control shows the server is up and holds
the same data, so the refusal is the authentication and not a dead or
filtered port. The collection list without `vsprobe`, the collection count
of 1 and the record count of 1 show that none of the refused requests
landed. On the patched state the refused anonymous add is aimed at `vsdemo`
and the refused delete names a record id that does not exist, so neither
could harm the seeded record. `/api/v2/version` and the heartbeat are served
without credentials in both states by design.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:chroma-api-exposure` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It lists the collections of the default
  database without credentials and matches a 200 whose body holds
  `configuration_json`, `hnsw_configuration` and `log_position`. Those words
  come from a collection entry, so the template needs at least one collection
  to exist; the seeded `vsdemo` provides it. An empty server answers `[]` and
  would not be reported. Its second request, `/api/v1/collections`, is
  answered with 400 by this release in both states.
- `nuclei:chromadb-detect` (info) fires on both states (3/3 each): it reads
  `/api/v1/heartbeat`, which the server answers with or without
  authentication, so it does not tell the states apart and is not listed in
  `detected_by`.
- A sweep with `-tags chromadb,chroma` reports nothing else.

## Building / running notes
The base is the official multi-arch `chromadb/chroma` image (amd64 and
arm64) pinned by its index digest. Nothing is built beyond the overlay
layer. The server runs as root inside the container, as the image ships it,
which works under the default capability set. Data is kept in the
container's own `/chroma/chroma` directory; no volume is needed.

The readiness check is `/api/v2/heartbeat`, which answers 200 without
credentials in both states. To refresh the digest:

```bash
docker buildx imagetools inspect chromadb/chroma:0.6.3
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
