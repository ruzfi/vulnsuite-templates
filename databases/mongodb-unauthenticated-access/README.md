# mongodb-unauthenticated-access

> Config-axis target: the same official `mongo` image in both states. The
> patched state differs only by the two environment variables that make the
> image start `mongod` with `--auth` and create an admin user.

## Design
Not a version bug. `mongod` does not enforce access control unless it is
started with `--auth` (or `security.authorization: enabled`), and the official
image starts it with `--bind_ip_all`, so a container published without
credentials serves every database to any client that can reach the port.

- vulnerable: the image as it starts with no credentials configured. The
  process is `mongod --bind_ip_all`.
- patched: `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` are
  set. The image's entrypoint creates that user in `admin` with the `root`
  role on first start and then runs `mongod --auth --bind_ip_all`. The bind
  address, the port and the data are the same, so the only difference is that
  a client has to authenticate first. The password is a long random string
  that is not in any scanner wordlist.

Both states overlay `files/common/vs-seed.js` into
`/docker-entrypoint-initdb.d/`, which the entrypoint runs once against the
empty data directory. It inserts one canary document into `vsdemo.canary`, so
there is real data to read in both states. The entrypoint drops to the
`mongodb` user before starting the server, as it does in a stock deployment.

## Verification
Both states run the same script, `files/common/vs-probe.js`, with the image's
own `mongosh` (`mongosh --nodb --quiet /opt/vs/vs-probe.js`). The script
connects to the container's non-loopback address, not `localhost`, so it
takes the same path a remote client takes and MongoDB's localhost exception
plays no part. It opens one connection without credentials and, when the
container has credentials configured, a second one with them.

| step | vulnerable (no authorization) | patched (`--auth`) |
| --- | --- | --- |
| `listDatabases` without credentials | `admin,config,local,vsdemo` | error code 13 `Unauthorized` |
| `find` on `vsdemo.canary` without credentials | the canary token | error code 13 `Unauthorized` |
| insert, read back, delete in `vsdemo.vsprobe` without credentials | `readback=1337 deleted=1` | error code 13 `Unauthorized` |
| `listDatabases` with the admin user (control) | (skipped, no credentials exist) | `admin,config,local,vsdemo` |
| `find` on `vsdemo.canary` with the admin user (control) | (skipped) | the canary token |
| count of `vsdemo.vsprobe` with the admin user (control) | (skipped) | 0 |

The vulnerable probe shows what the finding means: the database list and
stored data are readable and writable with no credentials. The write is one
probe document in its own collection, removed again in the same run together
with the collection; the seeded canary is only read.

The patched assertions are positive: the server's own `Unauthorized` error
(code 13) for each command, and then the same reads answered for the admin
user. That control shows the server is up, holds the same data and is fully
working, so the refusal is access control and not a dead or filtered port.
The final count of 0 shows the unauthenticated insert did not land.

The probe is an `exec` probe and not a raw wire-protocol dialogue because the
`OP_MSG` header carries bytes above 0x7f, which a YAML string step cannot
carry verbatim.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:mongodb-unauth` fires on the vulnerable state (3/3) and stays silent
  on the patched one (0/3). It sends one `OP_MSG` `getLog: startupWarnings`
  to `admin` and looks for `totalLinesWritten`; the patched server answers
  `Command getLog requires authentication` (code 13, `Unauthorized`).
- `nuclei:mongodb-detect` (info) fires on both states (3/3 each) and is not
  listed in `detected_by`: its `isMaster` handshake is answered before
  authentication, so it only says a MongoDB server is there.
- `nuclei:mongodb-info-enum` (info) is silent on both states (0/3 each): it
  sends `buildinfo` as a legacy `OP_QUERY`, which this server version no
  longer accepts for that command.

## Building / running notes
The base is the official multi-arch `mongo` image pinned by its index digest,
so the target runs natively on amd64 and arm64. Nothing is built beyond the
overlay layer. The first start initialises the data directory and restarts
`mongod` once, which takes a few seconds before the port answers. To refresh
the digest:

```bash
docker buildx imagetools inspect mongo:8.0.40
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
