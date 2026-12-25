# rethinkdb-unauthenticated-access

> Config-axis target: the same official `rethinkdb` 2.4.4 image in both
> states, toggled by `--initial-password` and `--no-http-admin` on the
> command line.

## Design
Not a version bug. RethinkDB creates its `admin` user with an empty password,
and the web administration UI on 8080 has no login of its own: its query
endpoint `/ajax/reql/` runs every query as `admin`. The official image starts
the server with `--bind all`, so a container started with no settings answers
any client on the web UI (8080) and on the client driver port (28015) as the
administrator: every database and table can be read, changed and dropped, and
accounts and permissions can be rewritten.

- `vulnerable` is the image exactly as published, with its own command
  (`rethinkdb --bind all`).
- `patched` overrides the command with
  `rethinkdb --bind all --initial-password <password> --no-http-admin`, the
  hardening the vendor documents: the first option sets the `admin` password
  on first start (a long random fake password that is in no scanner
  wordlist), the second does not start the web UI at all, since the UI cannot
  be put behind a password. Both parts are needed: a password alone still
  leaves `/ajax/reql/` answering as `admin`.

The image, the listen address, the driver port and the stored data are the
same in both states. A `seed` step runs `files/common/vs-seed.sh` over
loopback (with the password on the patched state). It waits for the driver
port and creates the database `vsdemo`, the table `canary` and one document
with a canary token.

The image ships no ReQL client, so `files/common/vs-reql` is a small client
written for the image's own `perl`: it speaks the driver port's legacy V0_4
handshake, in which the authorization key is the `admin` password, followed
by the JSON protocol. The server still accepts that handshake next to the
current SCRAM one and applies the same password check to it.

## Verification
One HTTP request is sent from outside the container; everything else is
`files/common/vs-rethink-probe`, run inside the container against its
non-loopback address so the requests take the network path a remote client
takes.

| check | vulnerable (as shipped) | patched (`--initial-password`, `--no-http-admin`) |
| --- | --- | --- |
| `POST /ajax/reql/open-new-connection` from outside | 200, a connection id | (port 8080 is asserted closed instead) |
| web UI: open a connection | ok | refused (curl exit 7, nothing listens) |
| web UI: read the canary through `/ajax/reql/` | the canary token | (not sent) |
| driver port, empty key: read the canary | the canary token | `ERROR: Incorrect authorization key.` |
| driver port, empty key: insert, read back, delete one document | `1337` read back, 1 deleted, 1 row left | (not sent) |
| driver port, wrong password (control) | (not sent) | `ERROR: Incorrect authorization key.` |
| driver port, the password (control) | (not sent) | the canary token, table holds 1 row |

The vulnerable probes show what the finding means: the stored data is
readable without credentials through both entry points, and it is writable.
The probes are benign. The probe document is deleted again in the same run
and the row count shows only the seeded document is left; the canary is only
read, and the web UI connection the probe opens is closed again.

The patched assertions are positive: the web UI port is closed, the server's
own handshake error for an empty key and for a wrong password, and then the
same read answered with the password. That control shows the server is up and
holds the same data, so the refusal is the authentication and not a dead or
filtered port. The row count of 1 shows nothing was written.

Both checks of the driver port run inside the container because the probe
kinds that connect from outside cannot send the handshake: its magic numbers
are not valid UTF-8 and a contract string cannot carry them.

## Detection
Run with nuclei v3.11.1 (nuclei-templates v10.5.4) against both states,
three times each (2026-12-25):

- `nuclei:rethinkdb-admin-console` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It requests `/#dashboard` on the web UI port
  and matches the title `RethinkDB Administration Console` with status 200.
  It is a panel detection, but the panel has no login, so reaching it is the
  finding; on the patched state nothing listens on 8080.

There is no stock template for the driver port. A server started with
`--initial-password` alone (web UI still on) or with `--no-http-admin` alone
(empty `admin` password on 28015) is outside what this target toggles.

## Building / running notes
The base is the official `rethinkdb:2.4.4-bookworm-slim` image (amd64, arm64
and s390x) pinned by its index digest. Nothing is built beyond the overlay
layer.

The readiness check is a TCP connect to 28015 because the patched state has
no HTTP port; the seed script then waits until the driver port completes a
handshake before it writes anything. The patched password is on the server's
command line, which is how `--initial-password` is given; it is a fake value
used only by this target. To refresh the digest:

```bash
docker buildx imagetools inspect rethinkdb:2.4.4-bookworm-slim
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
