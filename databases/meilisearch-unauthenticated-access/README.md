# meilisearch-unauthenticated-access

> Config-axis target: the same official `getmeili/meilisearch` image in both
> states, toggled by whether the server is started with a master key
> (`MEILI_MASTER_KEY`, with `MEILI_ENV=production`).

## Design
Not a version bug. Meilisearch protects its API only when it is launched with
a master key. In the default `development` environment the key is optional,
and without one the server prints "The server will accept unidentified
requests" and serves every index, document, settings, task and dump route to
any client. The official image listens on every interface (7700), so a
container started with no settings is in that state.

- `vulnerable` is the image as published, with no master key and the default
  `development` environment.
- `patched` sets `MEILI_ENV=production` and `MEILI_MASTER_KEY` (a long random
  fake key that is in no scanner wordlist). This is the documented way to run
  a reachable instance: `production` refuses to start without a master key of
  at least 16 bytes, and it also turns off the search preview page that
  `development` serves at `/`. The master key alone is what closes the API;
  it would do so in `development` as well.

Both states set `MEILI_NO_ANALYTICS=true` so the instance sends no telemetry.
The image, the listen address, the port and the stored data are the same in
both states. A `seed` step runs `files/common/vs-seed.sh` with the image's own
`curl` over loopback (with the master key on the patched state): it creates
the index `vsdemo` with one document, id `1`.

One route behaves the other way round and is used as a control: `/keys`
manages API keys, which are derived from the master key, so without a master
key it answers 401 `missing_master_key` to everyone. API keys can therefore
not be listed or created on the vulnerable state; they are also not needed
there, since nothing asks for one.

## Verification
The HTTP probes are requests to 7700 from outside the container.

| request | vulnerable (no master key) | patched (master key) |
| --- | --- | --- |
| `GET /health` (control) | 200 `available` | 200 `available` |
| `GET /version` | 200, `pkgVersion` 1.60.2 | 401 `missing_authorization_header` |
| `GET /keys` (control) | 401 `missing_master_key` | 401 `missing_authorization_header` |
| `GET /indexes` | 200, exactly `vsdemo` | 401, no `vsdemo` |
| `GET /indexes/vsdemo/documents/1` | 200, the canary token | 401, no token |
| `POST /indexes/vsdemo/search` `{"q":"seed"}` | 200, one hit with the token | 401, no token |
| `POST /indexes/vsprobe/documents` one document | 202, task enqueued | 401, no task |
| read back `/indexes/vsprobe/documents/1` | 200, `1337` | (not sent) |
| `DELETE /indexes/...` | `vsprobe`: 202, task enqueued | aimed at `vsdemo`: 401, no task |
| `POST /dumps` | 202, task enqueued | 401, no task |
| `GET /tasks` | 200, a succeeded `dumpCreation` with its `dumpUid` | 401 |
| `GET /indexes` again | `vsdemo` only, no `vsprobe` | (see control) |
| canary read with a wrong key (control) | (not sent) | 403 `invalid_api_key` |
| `/version`, `/indexes`, canary read, `/tasks`, `/keys` with the master key (control) | (not sent) | 200: the version, `vsdemo` only, the token, exactly one task (the seed), the default API keys |

Meilisearch applies every write asynchronously: the request is answered with
202 and a task, and the change lands when the task is processed. Two `exec`
probes on the vulnerable state run `files/common/vs-settle.sh`, which only
polls the task queue over loopback until it is empty and changes nothing.
They are there so that the read-back and the final index list are
deterministic; every assertion about access is made by the HTTP probes.

The vulnerable probes show what the finding means: the stored data is
readable directly and through a search, new data can be written and removed,
and a dump of the whole instance can be started, all without a key. The
writes are one probe index with one document, deleted again in the same run,
and the last probe shows it is gone; the seeded canary is only read. The dump
is a small file under `/meili_data/dumps` inside the container; it is not
downloadable over HTTP and goes away with the container.

The patched assertions are positive: Meilisearch's own 401 body for each
request without a key, its 403 for a wrong key, and then the same reads
answered with the master key. That control shows the server is up and holds
the same data, so the refusal is the authentication and not a dead or
filtered port. The task queue holding exactly one task (the seed's document
addition) shows that none of the refused writes, deletions or dumps was
accepted.

## Detection
Run with nuclei v3.11.1 (nuclei-templates v10.5.4) against both states, three
times each (2026-12-25):

- `nuclei:meilisearch-unauth` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends `GET /indexes` with no key and
  matches a 200 JSON body with the `results`, `offset`, `limit` and `total`
  fields of the index list; the patched server answers that request with 401.
- `nuclei:meilisearch-detect` (info) is silent on the vulnerable state (0/3)
  and fires on the patched one (3/3). It looks for `Meilisearch is running`
  in the body of `/`. The `production` environment answers `/` with that
  status JSON, while `development` serves the search preview page there, so
  the template follows the environment and not the flaw. It is not listed in
  `detected_by`.
- A sweep with `-tags meilisearch` reports nothing else.

## Building / running notes
The base is the official multi-arch `getmeili/meilisearch` image (amd64 and
arm64) pinned by its index digest. Nothing is built beyond the overlay layer.
Meilisearch runs as root inside the container, as the image ships it, which
works under the default capability set.

The readiness check is `/health`, which answers 200 without a key in both
states. To refresh the digest:

```bash
docker buildx imagetools inspect getmeili/meilisearch:v1.60.2
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
