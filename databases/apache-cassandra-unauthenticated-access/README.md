# apache-cassandra-unauthenticated-access

> Config-axis target: the same official `cassandra` image in both states. The
> vulnerable state keeps the authenticator and authorizer the image ships
> with; the patched state switches both on and replaces the built-in
> superuser.

## Design
Not a version bug. The stock `cassandra.yaml` carries
`authenticator: AllowAllAuthenticator` and `authorizer: AllowAllAuthorizer`,
and the official image listens for CQL clients on every interface
(`rpc_address: 0.0.0.0`). A container started as shipped therefore gives a
session with every permission to anyone who can reach port 9042: the server
never asks who the client is.

| key | vulnerable | patched |
| --- | --- | --- |
| `authenticator` | `AllowAllAuthenticator` (image default, untouched) | `PasswordAuthenticator` |
| `authorizer` | `AllowAllAuthorizer` (image default, untouched) | `CassandraAuthorizer` |
| built-in `cassandra` / `cassandra` superuser | not consulted | dropped, replaced by `vsadmin` with a long random password |

Both states start through `/usr/local/bin/vs-cassandra-start`, which sets the
`cassandra.yaml` keys named on its command line (none on the vulnerable
state) and then hands over to the image's own entrypoint, so the contract
lists the exact settings of each state.

The first start of a container is a seed pass with the native transport bound
to `127.0.0.1` only. It loads `files/common/vs-seed.cql` (keyspace `vsdemo`
with one canary row in `canary` and an empty `scratch` table), so there is
real data to read in both states. On the patched state the same pass logs in
once with the built-in `cassandra` / `cassandra` account, creates the
superuser named by `VS_SUPERUSER` / `VS_SUPERUSER_PASSWORD`, and drops the
`cassandra` role as that new superuser, which is the hardening the Cassandra
security documentation asks for after turning `PasswordAuthenticator` on. The
node is then drained and stopped, and the real start follows with the image's
normal listen addresses. Port 9042 is never reachable from outside the
container while the built-in account still exists. Cassandra only creates
the built-in role when the role table is empty, so it does not come back on
the second start.

## Verification
Each state has a `net` probe and an `exec` probe.

The `net` probe speaks native protocol v4. It sends a STARTUP frame with
`CQL_VERSION` 3.0.0 and nothing that could authenticate it, then a QUERY
frame for the canary row on the same connection.

| step | vulnerable | patched |
| --- | --- | --- |
| STARTUP | READY (opcode 0x02, empty body) | AUTHENTICATE (opcode 0x03) naming `org.apache.cassandra.auth.PasswordAuthenticator` |
| QUERY for `vsdemo.canary` | RESULT (opcode 0x08) with the column metadata and one row holding the canary value | ERROR (opcode 0x00), protocol error 0x000a, `Unexpected message QUERY, expecting SASL_RESPONSE`, and no canary value |

The `exec` probe runs `files/common/vs-cql-probe` with the image's own
`cqlsh` against the container's non-loopback address, the path a remote
client takes.

| step | vulnerable | patched |
| --- | --- | --- |
| connect without credentials | ok, `system_views.settings` reports `AllowAllAuthenticator` and `AllowAllAuthorizer` | refused, `Remote end requires authentication` |
| read `vsdemo.canary` | the canary value | (not reached) |
| insert a row with a random key into `vsdemo.scratch`, read it back, delete it | the note comes back, no row is left | (not reached) |
| connect as `cassandra` / `cassandra` | (skipped, no authentication) | refused, `Provided username cassandra and/or password are incorrect` |
| connect as `vsadmin` with a wrong password | (skipped) | refused, same server error for `vsadmin` |
| connect as `vsadmin` with the configured password (control) | (skipped) | ok, `PasswordAuthenticator` and `CassandraAuthorizer`, the canary value, and `system_auth.roles` holding `vsadmin` as the only role |

The vulnerable probe shows what the finding means: stored data read and
changed by a client that never identified itself. It is benign and undoes
what it does: the canary is only read, and the one scratch row it writes is
deleted again, which the `rows-left=0` count confirms. It can be repeated on
a running target.

The patched assertions are positive: the server's own AUTHENTICATE request
and protocol error at the wire level, its own `Bad credentials` answers for
the built-in account and for a wrong password, and then the same read
answered for the right password. That control shows the node is up, holds
the same data and is fully working, so the refusal is authentication and not
a dead or filtered port.

The first byte of every server frame is 0x84 (protocol v4, response
direction), which is not valid UTF-8 on its own, so the `net` expectations
match it with a single wildcard and pin every byte after it. The SASL
exchange is left to `cqlsh` in the `exec` probe.

## Detection
`detection: custom-only`. nuclei-templates v10.5.4 has no template that tells
an open Cassandra from one that asks for credentials. What it has was run
with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:cql-native-transport` (info) fires on the vulnerable state (3/3)
  and on the patched state (3/3). It sends bytes that are not a CQL frame
  and matches the `Invalid or unsupported protocol version` error, which the
  server sends before any authentication, so it only says a CQL native
  transport is there. It is not listed in `detected_by`.
- `nuclei:CVE-2021-44521` is silent on both states (0/1 each, run once
  through `-tags cassandra,cql`); it tests a different flaw that needs
  settings this target leaves at their defaults.

A detection for this finding has to complete the STARTUP exchange and look
at the answer: READY on an open node, AUTHENTICATE on a protected one. The
`net` probe above is that exchange.

## Building / running notes
The base is the official multi-arch `cassandra` image (amd64, arm64 and
others), pinned by its index digest, so the target runs natively on both
architectures. Nothing is built beyond the overlay layer. The JVM heap is
capped with `MAX_HEAP_SIZE=512M` and `HEAP_NEWSIZE=128M`. Because of the seed
pass the node boots twice on a first start: port 9042 opens after about one
and a half to two minutes, and only once the seed has run. The node keeps its
data inside the container, so every new container starts from an empty
single-node cluster and seeds again.

To refresh the digest:

```bash
docker buildx imagetools inspect cassandra:5.0.9
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
