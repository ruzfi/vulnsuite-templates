# graylog-default-login

> Config-axis target: the same official Graylog Open 6.1.16 image in both
> states, with MongoDB 6.0 and OpenSearch 2.15 as sidecars. The only
> difference is the value of `GRAYLOG_ROOT_PASSWORD_SHA2`.

## Design
Not a version bug, and not a password the software ships with. Graylog
refuses to start until `root_password_sha2` holds the SHA-256 of a password
for the root account (`admin` unless `root_username` says otherwise). The
vendor's Docker instructions printed a ready-made value for years,
`8c6976e5b5410415bde908bd4dee15dfb167a9c873fc4bb8a81f6f2ab448a918` with the
comment `Password: admin`, and that line was copied into countless compose
files. What the pinned release does with it was checked here before writing
the probes:

- Web interface: the login form posts JSON to `/api/system/sessions`.
  `admin` / `admin` answers 200 with a session id and an `authentication`
  cookie. No page asks for a new password; the root password cannot be
  changed in the interface at all, only in the configuration.
- REST API: every route under `/api` takes the pair as HTTP basic
  authentication.
- The account is the root user: `permissions` is `["*"]`, role `Admin`.

So anyone who reaches port 9000 with the copied pair is the Graylog
administrator.

- vulnerable: `GRAYLOG_ROOT_PASSWORD_SHA2` is the SHA-256 of `admin`.
- patched: the same variable holds the SHA-256 of a 23 character random
  password. Image, sidecars and every other setting are identical.

Only the open source edition is used: the `graylog/graylog` image, not
`graylog/graylog-enterprise`, and no license is installed.

## Verification
All probes are HTTP requests to port 9000 from outside the container.

| request | vulnerable (hash of `admin`) | patched (hash of a random password) |
| --- | --- | --- |
| `GET /api/` without credentials (control) | 200, version `6.1.16` | the same |
| `GET /api/system` without credentials (control) | 401, `Basic realm="Graylog Server"` | the same |
| `GET /api/system` as `admin` with a wrong password (control) | 401 | (not sent) |
| `POST /api/system/sessions` as `admin` with a wrong password (control) | 401, `Basic realm="Graylog Server session"`, no cookie | (not sent) |
| `POST /api/system/sessions` as `admin` / `admin` | 200, a session id for `local:admin` and the `authentication` cookie | 401, `Basic realm="Graylog Server session"`, no cookie, no session id |
| `GET /api/users/admin` as `admin` / `admin` | 200, `permissions` `["*"]`, role `Admin` | 401 |
| `GET /api/system` as `admin` / `admin` | 200, the node information, `lifecycle` `running` | 401 |
| `GET /api/users` as `admin` / `admin` | 200, the user list | 401 |
| the same four requests with the patched password (control) | (password not set) | the accepted answers of the vulnerable column |

The vulnerable probes show what the finding means: the copied pair signs in
the way the web interface does and is the root user on the API. `/api/users`
is a resource only an administrator may list. Every probe is a read apart
from the login itself, which only creates a session; no input, stream, user
or setting is created or changed. The wrong-password controls show the
server does check the password.

The patched assertions are positive: Graylog's own 401 for `admin` /
`admin` on the session resource and on basic authentication, and in the same
run the configured password doing everything the copied pair did on the
vulnerable state. Those controls show the server and its database are up and
the root account works, so the refusal is the different hash and not a dead
backend.

Graylog does not block an account or an address after failed logins, so the
refused attempts leave nothing behind.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:graylog-default-login` fires on the vulnerable state (3/3,
  extracting the session id from `/api/system/sessions`) and stays silent on
  the patched one (0/3). It first wants the unauthenticated `GET /api/` to
  name `cluster_id`, `node_id` and `version`, then posts `admin` / `admin` to
  the session resource and wants a 200 with `session_id` and `valid_until`;
  the patched server answers that post with 401. The configured password
  still signed in after the three patched runs.
- `graylog-panel` (info) is a fingerprint of the web interface and fires on
  both states, as expected.

## Building / running notes
`graylog/graylog`, `mongo` and `opensearchproject/opensearch` are official
and multi-arch (linux/amd64 and linux/arm64), pinned by their index digests,
so the target runs natively on both. Nothing is added to any image. Graylog
runs as the image's own non-root user and needs no extra capability.

OpenSearch runs as a single node with its security plugin switched off,
because Graylog Open talks to it over plain HTTP inside the target's network;
it is not published and is not what this target is about. MongoDB runs
without authentication for the same reason.

The three images are about 1.4 GB compressed together, hence the `heavy`
tag. Graylog and OpenSearch each run with a 512 MB heap; expect about 1.8 GB
of memory for the whole target and about half a minute on a fast host until
the API answers.

To refresh the digests, run `docker buildx imagetools inspect` on
`graylog/graylog:6.1.16`, `mongo:6.0.19` and
`opensearchproject/opensearch:2.15.0`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
