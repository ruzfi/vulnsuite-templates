# docker-registry-unauthenticated-access

> Config-axis target: the same official `registry` image in both states, with
> one small seeded repository. The patched state adds the built-in htpasswd
> authentication (three `REGISTRY_AUTH*` variables and an htpasswd file).

## Design
Not a version bug. The registry ships with no `auth` section in its
configuration, so every API v2 endpoint answers any client that can reach
port 5000. The image is meant to sit behind an authenticating proxy or to
have `auth` configured; publishing the port as it comes exposes the catalog,
every image and the push endpoints.

- `vulnerable`: the image as it starts by default, no auth.
- `patched`: `REGISTRY_AUTH=htpasswd`, `REGISTRY_AUTH_HTPASSWD_REALM` and
  `REGISTRY_AUTH_HTPASSWD_PATH`, plus `files/patched/htpasswd` with one bcrypt
  entry (user `vulnsuite`, a long random password that is not in any scanner
  wordlist). Nothing else changes: same storage, same listener, no TLS and no
  proxy, so the only difference is that a client has to authenticate first.

Both states carry the same pre-populated storage tree under
`files/common/storage/` (overlaid onto `/var/lib/registry`), so the catalog is
not empty and no seed step has to run. It holds one repository,
`internal/billing-api`, with one tag (`1.4.2`): an OCI manifest, a 514 byte
image config and a 209 byte gzip layer, eight files in total. The image is a
canary, not a runnable application: its config carries a made-up
`BILLING_API_TOKEN` environment value and its layer one `/app/.env` file with
a made-up database password, which is what a private registry typically
leaks. The tree was produced once by pushing those three blobs through the
API of the same pinned image and copying `/var/lib/registry` out.

`files/common/vs-registry-probe` is a POSIX shell script that only uses the
BusyBox tools already in the image (`nc`, `wget`, `awk`, `sed`, `sha256sum`).
It exists because the upload check needs the session URL from one response in
the next request, which a single `http` probe cannot do.

## Verification
From the host, over the published port:

| request | vulnerable (no auth) | patched (htpasswd) |
| --- | --- | --- |
| `GET /v2/` | 200, `Docker-Distribution-Api-Version: registry/2.0`, no challenge | 401, `WWW-Authenticate: Basic realm="Registry Realm"`, `UNAUTHORIZED` |
| `GET /v2/_catalog` | 200, `{"repositories":["internal/billing-api"]}` | 401 with the Basic challenge, no repository name |
| `GET` the image config blob | 200, the digest header and the canary `BILLING_API_TOKEN` | 401 with the Basic challenge, no canary |
| `POST /v2/internal/billing-api/blobs/uploads/` | (done by the script, see below) | 401 with the Basic challenge, no `Location` and no upload UUID |
| `GET /v2/_catalog` with a wrong password (control) | (not sent) | 401 |
| `GET /v2/_catalog` with the right password (control) | (not sent) | 200, the seeded repository |

Inside the container, `vs-registry-probe` walks the whole API on
127.0.0.1:5000 and prints one line per step:

| step | anonymous on vulnerable, and with credentials on patched | anonymous on patched |
| --- | --- | --- |
| `GET /v2/`, `/v2/_catalog`, `tags/list` | 200 each, the repository and its tag | 401 with the Basic challenge each |
| `GET manifests/1.4.2` | 200, the expected manifest digest | 401 |
| `GET` config and layer blobs | 200, SHA-256 of the body equals the digest asked for | 401 |
| `POST blobs/uploads/` | 202, a session URL for a new upload UUID | 401, the script stops here |
| `GET` the session URL | 204, `Range: 0-0` | (not sent) |
| `DELETE` the session URL | 204 | (not sent) |
| `GET` the session URL again | 404 `BLOB_UPLOAD_UNKNOWN` | (not sent) |
| `GET /v2/_catalog` again | identical to the first answer | (not sent) |

The vulnerable probes show the three things the finding means: the catalog is
listable, an image can be pulled in full (manifest, config and layer, each
checked against its digest) and the registry accepts the first step of a push
from an anonymous client. The upload session is opened and cancelled without
sending a byte, so no blob, manifest or tag is written and nothing is
deleted; the registry keeps an empty bookkeeping directory for the cancelled
session under `_uploads/`, which its own upload purge removes.

The patched assertions are positive: the registry's own 401 with the
`Basic realm="Registry Realm"` challenge and the `UNAUTHORIZED` error code on
every endpoint, a wrong password refused, and then the same walk (pull and
upload session included) succeeding with the right credentials. That control
shows the service is up and fully working, so the refusal is the
authentication and not a dead or filtered port.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:docker-registry` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It requests `/v2/_catalog` and looks for
  `"repositories":` in a JSON answer; the patched registry answers 401.

A sweep with the `docker`, `registry` and `misconfig` tags found nothing else
that tells the two states apart.

## Building / running notes
The base is the official multi-arch `registry` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. To refresh the digest:

```bash
docker buildx imagetools inspect registry:3.1.0
```

The image's default configuration also starts a debug listener on port 5001
(Prometheus metrics). It is the same in both states, is not declared as a
target port and is not part of this finding.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
