# mongo-express-default-login

> Config-axis target: the same official `mongo-express` image in both states,
> next to a pinned MongoDB sidecar. The patched state sets two environment
> variables, `ME_CONFIG_BASICAUTH_USERNAME` and `ME_CONFIG_BASICAUTH_PASSWORD`.

## Design
Not a version bug. mongo-express protects its whole web interface with HTTP
basic authentication when `useBasicAuth` is on, and the official image turns
it on (`ME_CONFIG_BASICAUTH=true` is baked into the image). The user name and
the password come from `ME_CONFIG_BASICAUTH_USERNAME` and
`ME_CONFIG_BASICAUTH_PASSWORD`; the image sets neither, so `config.default.js`
falls back to `admin` and `pass`. The server says so itself at start:
`basicAuth credentials are "admin:pass", it is recommended you change this in
your config.js!`. The image also runs with `ME_CONFIG_MONGODB_ENABLE_ADMIN=true`,
so whoever passes the basic auth sees and can change every database of the
connected MongoDB.

- vulnerable: the image as it ships, no configuration added. The vulnerable
  state is the image default.
- patched: the same image started with `ME_CONFIG_BASICAUTH_USERNAME` and
  `ME_CONFIG_BASICAUTH_PASSWORD` set to a new user name and a long random
  password, the two variables the project documents for this. Nothing else
  changes.

Both states connect to the `mongo` sidecar through the image's default
`ME_CONFIG_MONGODB_URL` (`mongodb://mongo:27017`). A seed step, the same in
both states, writes one document into `vsdb.canary` with the MongoDB driver
that ships in the image, so there is something to read. MongoDB itself runs
without access control on the target's private network and is not published;
it is the back end here, not the finding.

## Verification
All probes are HTTP `GET` requests to port 8081 from outside the container.
Nothing is created, changed or deleted through mongo-express.

| request | vulnerable (image default) | patched (credentials set) |
| --- | --- | --- |
| `GET /` without credentials (control) | 401 `Unauthorized`, `WWW-Authenticate: Basic` | the same |
| `GET /` as `admin` with a wrong password (control) | 401 `Unauthorized` | (not sent) |
| `GET /` as `admin` / `pass` | 200, the home page with the database list, `vsdb` in it | 401 `Unauthorized` |
| `GET /db/vsdb/canary` as `admin` / `pass` | 200, the collection view showing the canary document | 401 `Unauthorized`, no canary |
| `GET /db/vsdb/export/canary` as `admin` / `pass` | 200, the canary document as JSON | 401 `Unauthorized`, no canary |
| `GET /` as `admin` with the patched password (control) | (password not set) | 401 `Unauthorized` |
| `GET /` with the patched user name and password (control) | (credentials not set) | 200, the home page with `vsdb` in it |
| `GET /db/vsdb/export/canary` with the patched credentials (control) | (credentials not set) | 200, the canary document as JSON |

The vulnerable probes show what the finding means: the well-known pair opens
the administration interface, lists the databases and reads a document. The
no-credentials and wrong-password controls show mongo-express does check
credentials, so the 200 is the default pair and not an open interface. The
write side (add, edit and delete documents, drop collections and databases)
sits behind the same single check and is not exercised, to leave the data
alone.

The patched assertions are positive: the server's own 401 for `admin` /
`pass` on the three routes, and in the same run the configured credentials
reading the database list and the canary document. Those controls show the
server is up, connected to MongoDB and the document is there, so the refusal
is the changed credentials and not a dead listener or an empty database.

mongo-express has no lockout or rate limit on the basic auth, so the probes
and any scanner can be repeated freely.

## Detection
`detection: custom-only`. The installed nuclei templates (v3.11.1, run
2026-12-25) have no default-login check for mongo-express. The one template
for the product's access control was run three times against each state:

| template | vulnerable | patched |
| --- | --- | --- |
| `unauthenticated-mongo-express` | 0/3 | 0/3 |

It requests `/`, `/mongo-express/` and `/db/admin/system.users` without
credentials and wants a 200 with a Mongo Express page title. Both states
answer 401, which is correct: it looks for an interface with basic auth
switched off, a different finding. A run of the whole `http/default-logins`
directory against the vulnerable state reported nothing either. A check for
this target sends `Authorization: Basic YWRtaW46cGFzcw==` to `/` and looks for
a 200 with `<title>Home - Mongo Express</title>`.

## Building / running notes
The base is the official multi-arch `mongo-express:1.0.2` image and the
sidecar the official `mongo:8.0.40`, both pinned by index digest, so the
target runs natively on amd64 and arm64. vulnsuite adds the seed script as
one layer on top of the base; nothing is compiled. The sidecar's WiredTiger
cache is capped at 256 MB.

Older official images can behave differently: `mongo-express:0.54.0` sets
`ME_CONFIG_BASICAUTH_USERNAME` to an empty string, which switches basic auth
off, so it is open rather than on the default pair.

To refresh the digests:

```bash
docker buildx imagetools inspect mongo-express:1.0.2
docker buildx imagetools inspect mongo:8.0.40
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
