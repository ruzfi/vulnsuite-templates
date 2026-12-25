# kibana-unauthenticated-access

> Config-axis target: the same official `kibana` image in both states in
> front of a single-node Elasticsearch sidecar. The states differ by whether
> Elasticsearch has its security features on, and, on the patched side, the
> `kibana_system` credential Kibana then needs.

## Design
Not a version bug. Kibana has no user database of its own: it takes its
login from Elasticsearch. When the cluster behind it runs with the security
features off, Kibana serves its whole UI and API to any visitor. That
includes the Dev Tools console proxy, `POST /api/console/proxy`, which
relays any request to Elasticsearch, so reaching Kibana is the same as
reaching every index for reading and writing.

- vulnerable: the Elasticsearch sidecar is the official image as shipped.
  On this release line the security features are off under the Basic
  licence unless they are switched on, so Kibana starts without a login.
- patched: the sidecar is the same image with one line added to
  `elasticsearch.yml` (`xpack.security.enabled: true`), built from
  `sidecars/elasticsearch/`. The `elastic` user gets its password from
  `ELASTIC_PASSWORD`, the seed step sets a password for the built-in
  `kibana_system` user, and Kibana connects with it
  (`ELASTICSEARCH_USERNAME`, `ELASTICSEARCH_PASSWORD`). Kibana then
  redirects to its login page and answers API requests without a session
  with 401. Both passwords are long random strings that are in no scanner
  wordlist.

A per-state sidecar can only swap its image, not its environment, which is
why the patched setting lives in a one-line image layer and the sidecar's
environment is shared. `ELASTIC_PASSWORD` is therefore set in both states;
with security off it has no effect.

Shared settings:

- `discovery.type=single-node` and a fixed `cluster.name`: the node forms a
  cluster on its own and never joins another Elasticsearch node on the same
  docker network.
- `cluster.routing.allocation.disk.threshold_enabled=false`: a nearly full
  docker disk on the host does not stop the seed index from being allocated.
- `ingest.geoip.downloader.enabled=false` and Kibana's
  `TELEMETRY_ENABLED=false`: no outbound requests.
- a 512 MB Elasticsearch heap and a 768 MB Node.js old-space limit for
  Kibana.

Both states overlay `files/common/vs-seed.sh` and run it as the seed step
inside the Kibana container. It waits for Elasticsearch, sets the
`kibana_system` password when the state has one, creates the index `vsdemo`
(one shard, no replicas) with one canary document, then waits until Kibana
reports `/api/status` 200. Kibana starts before its credential is valid on
the patched state; it retries until the seed step has set the password.

## Verification
The same anonymous HTTP requests are sent to Kibana on port 5601 in both
states. Every console proxy request carries a `kbn-xsrf` header, which
Kibana requires on any POST and which is not a credential.

| request | vulnerable (security off) | patched (security on) |
| --- | --- | --- |
| `GET /api/status` | 200, the Kibana version | 401 `Unauthorized`, no version |
| proxy `GET /vsdemo/_doc/vs-canary` | 200, the canary token | 401 `Unauthorized`, no token |
| proxy `GET /_cat/indices` | 200, lists the open index `vsdemo` | 401 `Unauthorized`, no index name |
| proxy `PUT /vsprobe/_doc/vs-probe?refresh=true` | 201 `"result" : "created"` | 401 `Unauthorized` |
| proxy `GET /vsprobe/_doc/vs-probe` | 200, the value just written | (not sent) |
| proxy `DELETE /vsprobe` | 200 `"acknowledged" : true` | (not sent) |
| `GET /` | (not sent) | 302 to `/login?next=%2F` |
| proxy canary read with a wrong `elastic` password (control) | (not sent) | 401 `unable to authenticate user [elastic]` |
| proxy canary read as `elastic` (control) | (not sent) | 200, the canary token |
| proxy `GET /_cat/indices` as `elastic` (control) | (not sent) | 200, lists `vsdemo`, no `vsprobe` |

"proxy" is `POST /api/console/proxy?path=<url-encoded path>&method=<verb>`.

The vulnerable probes show what the finding means: stored data is readable
and writable through Kibana with no credentials. The write is one probe
document in its own index, which the last request deletes again; the seeded
canary is only read.

The patched assertions are positive: Kibana's own 401 for each anonymous
request, the redirect to the login page, a wrong password refused, and then
the same console proxy reads answered for the `elastic` user. That control
shows Kibana and the cluster are up, hold the same data and the proxy works,
so the refusal is authentication and not a dead service. The index list
without `vsprobe` shows the anonymous write did not land.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:exposed-kibana` (medium, "Exposed Kibana") is silent on both
  states (0/3 each). It requests `/`, `/app/kibana` and `/app/kibana/` and
  looks for `kibanaWelcomeView`, `kibanaWelcomeLogo` or `kibanaWelcomeTitle`
  with status 200. This Kibana names its loading screen `kbnWelcomeView` and
  `kbnWelcomeTitle`, so the words never match, and `detection` is
  `custom-only`. A local copy of the template that also accepts the
  `kbnWelcome*` names fires on the vulnerable state (3/3, on `/app/kibana`,
  which answers 200) and stays silent on the patched one (0/3, the same path
  answers 302 to the login page).
- `nuclei:kibana-panel` (info) fires on both states (3/3 each): on
  `/app/home` on vulnerable and on `/login?next=%2F` on patched. It
  identifies Kibana and says nothing about whether a login is in front of
  it.
- A run of every template tagged `kibana`, `elastic` or `elasticsearch`
  (out-of-band templates excluded) reports only `nuclei:kibana-panel`, on
  both states.

## Building / running notes
The Kibana base and the Elasticsearch sidecar are the official multi-arch
images (`linux/amd64`, `linux/arm64`) pinned by their index digests. The
patched sidecar is built from `sidecars/elasticsearch/Dockerfile`, which is
the same pinned image plus the one configuration line. The healthcheck is a
TCP check because `/api/status` answers 401 on the patched state; the seed
step waits for Kibana itself. To refresh the digests:

```bash
docker buildx imagetools inspect docker.elastic.co/kibana/kibana:7.17.29
docker buildx imagetools inspect docker.elastic.co/elasticsearch/elasticsearch:7.17.29
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
