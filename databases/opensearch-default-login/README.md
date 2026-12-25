# opensearch-default-login

> Config-axis target: the same OpenSearch release image in both states. The
> vulnerable state runs the security plugin's demo configuration as shipped;
> the patched state replaces its internal users file before the first start.

## Design
Not a version bug. The official image runs the security plugin's
`install_demo_configuration.sh` on first start unless
`DISABLE_INSTALL_DEMO_CONFIG=true` is set. In this release the script turns
on TLS with demo certificates and lets the node fill its security index from
the files in `config/opensearch-security/`. The `internal_users.yml` shipped
there defines seven accounts, each with the account name as its password:
`admin` (backend role `admin`, mapped to `all_access`), `kibanaserver`,
`kibanaro`, `logstash`, `readall`, `snapshotrestore` and `anomalyadmin`. The
script does not ask for a password and does not change the file.

- vulnerable: the image with the demo configuration as shipped. The
  vulnerable state is what `docker run` of the image gives.
- patched: the same image with
  `files/patched/internal_users.yml` laid over
  `config/opensearch-security/internal_users.yml`. It keeps `admin` and the
  `kibanaserver` service account with new bcrypt hashes (made with the
  image's own `plugins/opensearch-security/tools/hash.sh`) and drops the five
  other demo accounts. The node reads the file when it initialises the
  security index on first start, so the well-known pairs never exist. Roles,
  role mappings, TLS and every other setting are the same.

Both states seed one index, `vsdemo`, holding one document, `vs-canary`, with
the token `vs-canary-6b2f90d4a1e7`.

The patched state changes only the accounts. The demo certificates, among
them the `kirk` admin client certificate whose key ships in the image, are
still in place in both states; that is a separate finding and this target
does not exercise it.

## Verification
The REST API on 9200 is HTTPS with the demo certificate, which is not signed
by a public authority. The port is declared `protocol: https`; the HTTP
probes go to it from outside the container. `files/common/vs-demo-accounts`
is a small script run inside the container that sends one
`GET /_plugins/_security/authinfo` per demo account, each with the account
name as password, and prints the status codes.

| request | vulnerable (demo accounts) | patched (accounts replaced) |
| --- | --- | --- |
| `GET /vsdemo/_doc/vs-canary` without credentials (control) | 401 with a `Basic realm="OpenSearch Security"` challenge, no canary | the same |
| the same as `admin` with a wrong password (control) | 401, no canary | (not sent) |
| `GET /` as `admin` / `admin` | 200 with the cluster name and version | 401, no cluster name |
| `GET /_plugins/_security/authinfo` as `admin` / `admin` | 200: user `admin`, backend role `admin`, role `all_access` | 401 |
| `GET /vsdemo/_doc/vs-canary` as `admin` / `admin` | 200 with the canary token | 401, no canary |
| `GET /_plugins/_security/api/internalusers` as `admin` / `admin` | 200 with the user list | (not sent) |
| `GET /vsdemo/_doc/vs-canary` as `readall` / `readall` | 200 with the canary token | 401, no canary |
| `vs-demo-accounts` (all seven name / name pairs) | seven times 200 | seven times 401 |
| `GET /`, `authinfo`, the canary and the user list as `admin` with the new password (control) | (not sent) | 200 each; the user list holds `admin` and `kibanaserver` only |
| `authinfo` as `kibanaserver` with the new password (control) | (not sent) | 200 |

The vulnerable probes show what the finding means: the well-known pair is
the `all_access` administrator. It reads a document an anonymous request
cannot read and it reads the security plugin's own user list, an endpoint
only an administrator may call. The wrong-password control shows the node
does check the password, so the successes are the default pair and not an
open node. Every probe is a GET; nothing is written or changed.

The patched assertions are backed by a positive control in the same run: the
same four requests succeed with the new password, so the node is up, the
canary is there and the 401 answers are about the credentials, not a dead
port or an empty index.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25):

| template | vulnerable | patched |
| --- | --- | --- |
| `opensearch-dashboard-default-login` (`http/default-logins/opensearch-default-login.yaml`) | 0/3 | 0/3 |

The template posts `admin` / `admin` as JSON to `/auth/login`, the login
route of OpenSearch Dashboards. The engine's REST API has no such route and
answers `400 no handler found for uri [/auth/login]` in both states, which is
correct for the template: it checks a Dashboards instance, not the node
behind it. A run of the whole `http/default-logins` directory and of the
`opensearch` and `elasticsearch` tags against the vulnerable state reported
nothing either. A check for this target sends
`Authorization: Basic YWRtaW46YWRtaW4=` to `/_plugins/_security/authinfo` and
looks for a 200 with `"user_name":"admin"`.

One thing to know when writing such a check: on this release a valid basic
auth header is answered with 401 when it is sent on a connection that has
just carried an unauthenticated `POST` to a route without a handler (seen
with `POST /auth/login` followed by `GET /_plugins/_security/authinfo` on one
keep-alive connection). Send the authenticated request first or on its own
connection.

## Building / running notes
The base is the official multi-arch image, pinned by its index digest, and
runs natively on amd64 and arm64 as the image's own non-root user. Nothing
is built beyond the overlay layer. The node runs as a single node
(`discovery.type: single-node`) with a 512 MB heap and takes about half a
minute to start; the seed step waits until the security index is initialised
and the cluster is yellow before it writes the canary. A scanner has to
accept the self-signed demo certificate. To refresh the digest:

```bash
docker buildx imagetools inspect opensearchproject/opensearch:2.11.1
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
