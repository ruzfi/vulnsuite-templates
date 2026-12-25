# traefik-api-insecure-exposure

> Config-axis target: the official Traefik image in both states, differing
> only by `api.insecure` in the static configuration and by one router plus
> one basicAuth middleware in the dynamic configuration.

## Design
Not a version bug. `api.insecure: true` makes Traefik create its own internal
routers for the API and the dashboard on the `traefik` entrypoint (8080) with
no authentication; the documentation describes that mode as not meant for
production. Both states run the multi-arch `traefik` image pinned by digest
with a static configuration (`/etc/traefik/traefik.yml`) and a file-provider
dynamic configuration (`/etc/traefik/dynamic.yml`):

- two entrypoints: `web` (80, the primary port) and `traefik` (8080, also
  published);
- a `site` router that sends `/` to the `backend` service, a
  `traefik/whoami` sidecar reached as `http://traefik-backend:80`;
- a `site-internal` router for `/internal` on the same service, protected by
  the `internal-auth` basicAuth middleware (one bcrypt user entry).

The states:

- vulnerable: `api.insecure: true`. Anyone who can reach 8080 gets the
  dashboard and the whole API, which returns the routers, the backend address
  and the `internal-auth` definition with its user hash.
- patched: `api.insecure: false`, and the dynamic configuration adds an `api`
  router on the `traefik` entrypoint (``PathPrefix(`/api`) ||
  PathPrefix(`/dashboard`)``, service `api@internal`) behind a second
  basicAuth middleware, `api-auth`. This is the documented secure setup. The
  API and the dashboard stay on the same port and paths, so the two states
  answer the same requests, with a 401 challenge (realm `traefik`) in front.
  The password is a long random string that is not in any scanner wordlist.

What the patched state does and does not cover:

- An authenticated operator still reads the same data, including the
  `internal-auth` hash; the control probe shows that. The fix is who may ask,
  not what the API returns.
- Basic authentication runs over plain HTTP here; no TLS is configured.
- `checkNewVersion` and `sendAnonymousUsage` are off in both states so the
  target makes no outbound request.

## Verification
All probes are plain HTTP requests from outside. Those on the API use the
`traefik` entrypoint (container port 8080).

| request | vulnerable | patched, no credentials | patched, basic auth (control) |
| --- | --- | --- | --- |
| `GET /api/http/middlewares/internal-auth@file` | 200, no challenge, the `vsbackend` bcrypt entry | 401, realm `traefik`, no user data (also with a wrong password) | 200, the `vsbackend` bcrypt entry |
| `GET /api/http/services/backend@file` | 200, `http://traefik-backend:80` | 401, realm `traefik` | not sent |
| `GET /api/entrypoints` | 200, both listener addresses | 401, realm `traefik` | not sent |
| `GET /dashboard/` | not sent | 401, realm `traefik` | not sent |
| `GET /api/rawdata` | not sent | not sent | 200, the `api@file` router with `api-auth@file` in front of `api@internal`, and no `api@internal` or `dashboard@internal` router |
| `GET /internal` on port 80 | 401, realm `internal` | 401, realm `internal` | not sent |

The vulnerable probes assert the disclosure itself: the hash and the backend
address come from the dynamic configuration file, so only the real API
answering without a challenge can return them. The patched refusals are
positive (Traefik's own basicAuth challenge with the configured realm), and
the control reads the same middleware with the operator credentials, so the
refusals come from authentication and not from a broken or filtered service.
The `rawdata` control also shows that insecure mode is really off: the
internal API and dashboard routers that it creates are gone and the only
route to the API is the protected one. The last row shows that the hash the
API hands out guards a live route in both states. Nothing is written.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state against the `traefik` entrypoint (8080):

| template | vulnerable | patched |
| --- | --- | --- |
| `traefik-api-enabled` (`/api/rawdata`, `/api/http/routers`) | fires 3/3 | silent 3/3 |
| `traefik-dashboard-detect` (`/dashboard/`) | silent 3/3 | silent 3/3 |
| `traefik-default-certificate` (ssl, info) | fires | fires |

`traefik-dashboard-detect` looks for the description tag of the older
dashboard (`<meta name=description content="Traefik UI">`); this release
serves `content="Traefik Proxy"`, so it does not match even though the
dashboard is open on the vulnerable state. `traefik-default-certificate` is a
technology fingerprint and not a detector for this finding: every Traefik
entrypoint answers a TLS handshake with the built-in default certificate, on
both states and on port 80 as well.

Against the `web` entrypoint (80) `traefik-api-enabled` is silent on both
states, as expected: the API is not routed there.

## Building / running notes
The primary port is 80 because the readiness check (`GET /` answered by the
backend) proves the file provider has loaded the dynamic configuration in
both states; on 8080 the patched state answers 401 or 404. Port 8080 is
declared with `publish: true`, so it is published and listed for scanners
next to port 80. Point a scanner at the 8080 URL.

To refresh the pinned digests:

```bash
docker buildx imagetools inspect traefik:v3.7.15 | grep -m1 Digest
docker buildx imagetools inspect traefik/whoami:v1.11.0 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
