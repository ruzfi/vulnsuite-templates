# minio-default-login

> Config-axis target: the same MinIO release image in both states. The patched
> state sets `MINIO_ROOT_USER` and `MINIO_ROOT_PASSWORD`; the vulnerable state
> leaves them unset.

## Design
Not a version bug. A MinIO server takes its root account from the
`MINIO_ROOT_USER` and `MINIO_ROOT_PASSWORD` environment variables. When they
are not set it falls back to the pair compiled into the binary, `minioadmin` /
`minioadmin` (`DefaultAccessKey` and `DefaultSecretKey` in
`internal/auth/credentials.go`), and says so at startup. Checked live on the
pinned image, the vulnerable container logs:
`Detected default credentials 'minioadmin:minioadmin', we recommend that you
change these values with 'MINIO_ROOT_USER' and 'MINIO_ROOT_PASSWORD'
environment variables`.

The root account is not bound to any policy: it may call every S3 operation
on every bucket and every admin API, and the same pair opens the web console.

- vulnerable: `minio server` with no credentials in the environment. The
  vulnerable state is the software default.
- patched: the same image and command with `MINIO_ROOT_USER=vulnsuite` and a
  long random `MINIO_ROOT_PASSWORD`. Nothing else changes: same listeners,
  same console, same data layout. With the variables set there is no
  `minioadmin` account at all, so the well-known pair is an unknown access
  key.

Each state seeds one bucket, `vulnsuite`, holding one object,
`canary/minio-default-login.txt`, with the content
`vulnsuite-minio-default-login-canary`. The bucket has no anonymous policy.

## Verification
HTTP probes go to the console on 9001 (the primary port) and to the S3 API on
9000 from outside the container. `files/common/vs-minio-probe` is a small
shell script run inside the container: it takes an access key and a secret
key and uses the image's own `mc` to send S3 and admin API requests signed
with that pair (AWS Signature V4), printing one line per step.

| request | vulnerable (no credentials set) | patched (root credentials set) |
| --- | --- | --- |
| `GET /vulnsuite/canary/minio-default-login.txt` on 9000, unsigned (control) | 403 `AccessDenied`, no canary | the same |
| `POST /api/v1/login` as `minioadmin` with a wrong secret (control) | 401 `invalid login`, no cookie | (not sent) |
| `POST /api/v1/login` as `minioadmin` / `minioadmin` | 204 with a `token` session cookie | 401 `invalid login`, no cookie |
| `POST /api/v1/login` with the configured pair (control) | (not sent) | 204 with a `token` session cookie |
| probe signed with `minioadmin` and a wrong secret (control) | every step `SignatureDoesNotMatch` | (not run) |
| probe signed with `minioadmin` / `minioadmin` | bucket list shows `vulnsuite`, the canary is read, a bucket and a user are created and removed | every step `InvalidAccessKeyId` |
| probe signed with the configured pair (control) | (not run) | bucket list, canary, bucket and user steps all succeed |

The vulnerable probes show what the finding means: the well-known pair is
root on both interfaces. The console hands out a session, and signed S3
requests list the buckets and return the canary object, which an unsigned
request cannot read. The write steps are the smallest ones that show write
and admin rights: an empty bucket `vs-probe` is created and removed, then a
user `vs-probe` with no policy attached is created and removed, both in the
same run. No object is changed and no policy or setting is touched. The
wrong-secret controls show the server does check the secret, so the
successes are the default pair and not an open server.

The patched assertions are positive: the console's own `invalid login`
answer and the S3 error code `InvalidAccessKeyId` for a pair that no longer
exists, next to the same console login and the same signed steps succeeding
with the configured pair in the same run. That control shows the server is
up, the canary is there and the refusals are about the credentials, not a
dead port or an empty store.

The signed requests are an `exec` probe because a Signature V4 header covers
the request time and expires after a few minutes, so it cannot be written
into the contract as a fixed HTTP probe.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:minio-default-login` fires on the vulnerable state (3/3, reporting
  `minioadmin` / `minioadmin`) and stays silent on the patched one (0/3). It
  posts the pair to the console's `/api/v1/login` and looks for a 204 answer
  with a `token` cookie; the patched console answers 401. It has to be
  pointed at the console port (9001): against the S3 port (9000) it is silent
  in both states, because that port does not serve the console API.
- `nuclei:minio-console` (info) fires on both states and is not listed in
  `detected_by`: the login page is there either way.

## Provenance
MinIO has withdrawn its own images (`minio/minio`, `quay.io/minio/minio`), so
both states run Bitnami's multi-arch packaging of the release,
`bitnamilegacy/minio`. Its binary is built from the upstream release tag:
`minio --version` reports commit `0d7408fc9969…`, the commit the
`RELEASE.2025-04-22T22-12-26Z` tag points at. The command bypasses Bitnami's
setup script and runs `minio server` directly, as upstream's image does. That
matters here: Bitnami's script would set its own root credentials, while the
bare binary uses MinIO's built-in pair.

## Building / running notes
The base is pinned by its index digest and runs natively on amd64 and arm64.
Nothing is built beyond the overlay layer that adds the probe script. The
server keeps its single drive in the image's `/bitnami/minio/data` volume,
writable by the image's non-root user. Port 9001 (console) is the primary
port and 9000 (S3 API) is published as a secondary one. This release is the
last one whose console still carries the full administration UI. To refresh
the digest:

```bash
docker buildx imagetools inspect bitnamilegacy/minio:2025.4.22-debian-12-r2
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
