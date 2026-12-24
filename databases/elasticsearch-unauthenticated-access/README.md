# elasticsearch-unauthenticated-access

> Config-axis target: the same official `elasticsearch` image in both states
> as a single-node cluster. The states differ by `xpack.security.enabled`
> and, on the patched side, a password for the built-in `elastic` user.

## Design
Not a version bug. With `xpack.security.enabled: false` the REST API has no
authentication at all, and the container image binds the HTTP port to every
interface, so a node published that way serves its cluster information, its
index list and every document to any client that can reach port 9200.

- vulnerable: `xpack.security.enabled=false`. Every REST request is answered
  without credentials.
- patched: `xpack.security.enabled=true` and `ELASTIC_PASSWORD` set, which
  the image uses as the password of the built-in `elastic` superuser. The
  same requests now need credentials. The password is a long random string
  that is not in any scanner wordlist.

Settings shared by both states (`service.environment`):

- `xpack.security.http.ssl.enabled=false`: HTTP stays plain in both states,
  so the only difference between them is authentication, not transport
  encryption. A production node should turn HTTP TLS on as well; this target
  leaves it off on purpose to isolate the one finding.
- `discovery.type=single-node` and a fixed `cluster.name`: the node forms a
  cluster on its own and never joins another Elasticsearch node on the same
  docker network, so a patched node cannot end up serving from a vulnerable
  one or the other way round.
- `cluster.routing.allocation.disk.threshold_enabled=false`: the disk
  watermarks are off, so a nearly full docker disk on the host does not stop
  the seed index from being allocated or make it read-only.
- a 512 MB heap.

Both states overlay `files/common/vs-seed.sh` and run it as the seed step. It
waits for the node to answer, creates the index `vsdemo` (one shard, no
replicas) and stores one canary document, so there is real data to read in
both states. On the patched state it authenticates as `elastic` with the
password from the environment.

## Verification
The same anonymous HTTP requests are sent to port 9200 in both states.

| request | vulnerable (security off) | patched (security on) |
| --- | --- | --- |
| `GET /` | 200, the cluster name and version | 401 `security_exception`, `missing authentication credentials`, `WWW-Authenticate: Basic realm="security"`, no cluster name |
| `GET /_cat/indices` | 200, lists the open index `vsdemo` | 401 `security_exception`, no index name |
| `GET /vsdemo/_doc/vs-canary` | 200, the canary token | 401 `security_exception`, no token |
| `PUT /vsprobe/_doc/vs-probe?refresh=true` | 201 `"result":"created"` | 401 `security_exception` |
| `GET /vsprobe/_doc/vs-probe` | 200, the value just written | (not sent) |
| `DELETE /vsprobe` | 200 `"acknowledged":true` | (not sent) |
| `GET /` with a wrong `elastic` password (control) | (not sent) | 401 `unable to authenticate user [elastic]` |
| `GET /` as `elastic` (control) | (not sent) | 200, the cluster name and version |
| `GET /_cat/indices` as `elastic` (control) | (not sent) | 200, lists `vsdemo`, no `vsprobe` |
| `GET /vsdemo/_doc/vs-canary` as `elastic` (control) | (not sent) | 200, the canary token |

The vulnerable probes show what the finding means: cluster information, the
index list and stored data are readable, and data is writable, with no
credentials. The write is one probe document in its own index, which the last
request deletes again; the seeded canary is only read.

The patched assertions are positive: Elasticsearch's own `security_exception`
with status 401 for each request, a wrong password refused, and then the same
reads answered for the `elastic` user. That control shows the node is up,
holds the same data and is fully working, so the refusal is authentication
and not a dead or filtered port. The index list without `vsprobe` shows the
anonymous write did not land.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:elasticsearch` (low, "ElasticSearch Information Disclosure") fires
  on the vulnerable state (3/3) and stays silent on the patched one (0/3).
  It requests `/?pretty` and looks for `"number" :` with status 200; the
  patched node answers 401.
- `nuclei:elasticsearch-default-login` is silent on both states (0/3 each).
  It posts `elastic` / `changeme` to Kibana's `/internal/security/login`,
  which an Elasticsearch node does not serve, so it says nothing about this
  target.
- A run of every template tagged `elasticsearch` or `elastic` (out-of-band
  templates excluded) reports only `nuclei:elasticsearch`, on the vulnerable
  state.

## Building / running notes
The base is the official multi-arch image (`linux/amd64`, `linux/arm64`)
pinned by its index digest. Nothing is built beyond the overlay layer. The
node runs as uid 1000 (`service.user`) so the image's entrypoint does not
need to drop privileges. The healthcheck is a TCP check because `GET /`
answers 401 on the patched state; the seed step waits for the cluster itself.
To refresh the digest:

```bash
docker buildx imagetools inspect docker.elastic.co/elasticsearch/elasticsearch:8.19.26
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
