# prometheus-unauthenticated-access

> Config-axis target: the same official `prom/prometheus` image in both
> states, toggled by a `--web.config.file` that defines `basic_auth_users`.

## Design
Not a version bug. Prometheus has no authentication of its own unless it is
started with a web configuration file, and the official image listens on
every interface, so a server started the usual way answers any client on
9090: the query API returns every stored series, `/api/v1/targets` and
`/api/v1/status/config` return the scrape targets and the loaded
configuration, and when the operator has switched on the admin API and the
lifecycle endpoints those are open as well.

- `vulnerable` runs the server with no web configuration file.
- `patched` adds `--web.config.file=/etc/prometheus/web.yml`, a file with one
  `basic_auth_users` entry (`vsoperator` and the bcrypt hash of a long random
  fake password that is in no scanner wordlist).

Both states run the same image with `--web.enable-admin-api` and
`--web.enable-lifecycle`, so the admin API and the lifecycle endpoints are
enabled on both and only the authentication differs. The scrape configuration
is the same too: a self-scrape job and a job `billing-exporter` whose target
`billing-db-01.vs-internal.invalid:9104` is scraped with a URL parameter
`api_key=vs-canary-5d81f0c3a7b2` and carries a label
`owner="vs-canary-owner-e42b"`. That host is under the reserved `.invalid`
domain, so it never resolves and the job stays down; it is there for what its
definition discloses. The one difference between the two `prometheus.yml`
files is a `basic_auth` block on the self-scrape job of the patched state:
without it the server could no longer scrape itself once authentication is
on. Prometheus masks that password as `<secret>` when it prints its
configuration. Values placed in `params`, target addresses and labels are not
masked, which is why the canary sits there.

A `seed` step runs `files/common/vs-wait.sh` inside the container. It writes
nothing: it polls `up` over loopback (with the credentials on the patched
state) until the first scrape of both jobs is stored, so the query probes
read real samples.

## Verification
All probes are HTTP requests to 9090 from outside the container.

| request | vulnerable (no web config) | patched (basic auth) |
| --- | --- | --- |
| `GET /api/v1/status/buildinfo` | 200, the release, no `WWW-Authenticate` | 401 `Unauthorized`, `WWW-Authenticate: Basic` |
| `GET /api/v1/status/config` | 200, the `billing-exporter` job with its `api_key` value | 401, no canary |
| `GET /api/v1/targets` | 200, the scrape URL with the internal host and `api_key` | 401, no canary |
| `GET /api/v1/query?query=up{job="billing-exporter"}` | 200, the series with the `owner` label, value `0` | 401, no canary |
| `GET /api/v1/query?query=prometheus_build_info` | 200, the self-scraped series, value `1` | (see control) |
| `GET /api/v1/status/flags` | 200, admin API and lifecycle on, empty `web.config.file` | 401 |
| `GET /metrics` | (not sent) | 401 |
| `POST /api/v1/admin/tsdb/clean_tombstones` | 204 | 401 |
| `POST /-/reload` | 200 | 401 |
| config with `vsoperator` and a wrong password (control) | (not sent) | 401, no canary |
| every request above with the password (control) | (not sent) | 200 or 204 with the same content; flags show `web.config.file` set |

The vulnerable probes show what the finding means: stored metrics, internal
host names and a scrape credential are readable, and the administrative
endpoints accept calls, all without credentials. The two POST requests are
the harmless members of their families. `clean_tombstones` removes data that
was already deleted, and nothing has been deleted here, so it is a no-op that
only proves the TSDB admin API (which also holds `delete_series` and
`snapshot`) takes unauthenticated calls. `/-/reload` re-reads the same
configuration file and proves the lifecycle handler (which also holds
`/-/quit`) does. No series is deleted, no snapshot is taken and the server is
not shut down.

The patched assertions are positive: the server's own 401 body and Basic
challenge for every unauthenticated request and for a wrong password, then
the same requests answered with the password. That control shows the server
is up, holds the same configuration and data and still has the admin API and
lifecycle endpoints enabled, so the refusal is the authentication and not a
dead port or a disabled feature. The credentialed configuration read also
asserts that the self-scrape password does not appear in the output.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:prometheus-unauth` (high) fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It requests `/config` and
  `/api/v1/status/config` and matches a 200 whose body holds `global:`,
  `scrape_configs:` and `scrape_interval`; the API path is the one that
  matches on this release.
- `nuclei:prometheus-flags` (info) fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It reads `/api/v1/status/flags` and
  matches `"data":` and `"config.file":` in a JSON 200.
- `nuclei:prometheus-config` and `nuclei:prometheus-targets` are silent on
  both states (0/3 each). Both look for the text `"status": "success"` with a
  space after the colon (the first also with a trailing colon), and the
  server writes compact JSON, `"status":"success"`. With that word corrected
  in a local copy, both fire on the vulnerable state (3/3) and stay silent on
  the patched one (0/3). They are not listed in `detected_by` because the
  published templates do not fire.
- `nuclei:prometheus-exposed-panel` is silent on both states (0/3 each): it
  looks for the page title on `/graph`, which this release answers with a
  redirect to `/query`.
- `nuclei:prometheus-metrics` is silent on both states (0/3 each): its
  negative matcher excludes any body containing `kube`, and the server's own
  `/metrics` lists its Kubernetes service discovery counters.
- `nuclei:prometheus-exporter`, `nuclei:prometheus-log` and
  `nuclei:thanos-prometheus-exposure` are silent on both states (0/3 each):
  they target exporters, Spring Boot actuators and Thanos, not the server.

## Building / running notes
The base is the official multi-arch `prom/prometheus` image (amd64, arm64,
arm/v7 and more) pinned by its index digest. Nothing is built beyond the
overlay layer. The readiness check is a TCP check because every HTTP path,
`/-/healthy` and `/-/ready` included, answers 401 on the patched state; the
seed step covers the wait for the first scrape. The image runs as `nobody`,
so the overlaid files are world-readable. To refresh the digest:

```bash
docker buildx imagetools inspect prom/prometheus:v3.17.0
```

To produce a different password hash for `files/patched/web.yml`:

```bash
htpasswd -nbBC 10 vsoperator '<password>'
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
