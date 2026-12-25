# neo4j-unauthenticated-access

> Config-axis target: the same official `neo4j` 5.26 Community image in both
> states, toggled by whether the server runs with authentication
> (`NEO4J_AUTH=none` against `NEO4J_AUTH=neo4j/<password>`).

## Design
Not a version bug. Neo4j has one switch, `dbms.security.auth_enabled`, and
with it off the server never asks for credentials: every request on the HTTP
API and every Bolt session runs with full privileges on every database,
including `system`. The official image turns the switch off when
`NEO4J_AUTH=none` is set, a form many quick-start commands and compose files
use, and it listens on every interface, so such a container hands the whole
graph to any client that reaches 7474 or 7687.

- `vulnerable` sets `NEO4J_AUTH=none`.
- `patched` sets `NEO4J_AUTH=neo4j/<password>` instead (a long random fake
  password that is in no scanner wordlist). The entrypoint then sets that
  password for the `neo4j` user on first start and leaves authentication on,
  which is the server default.

The image, the listen addresses, the ports and the stored data are the same
in both states. A `seed` step runs `files/common/vs-seed.sh` with the image's
own `cypher-shell` over loopback (with the password on the patched state): it
waits until Bolt answers and creates one node with the label `Canary`.

A current 5.26 LTS release is used so that the patched state has no known way
around its authentication.

## Verification
The `http` probes go to 7474 from outside the container. Each one posts a
Cypher statement to `/db/<database>/tx/commit` unless noted.

| request | vulnerable (auth off) | patched (auth on) |
| --- | --- | --- |
| `GET /` (control) | 200, version 5.26.35, community | the same |
| read the canary node | 200, the canary token, no `WWW-Authenticate` | 401 `Neo.ClientError.Security.Unauthorized`, `No authentication header supplied.`, `WWW-Authenticate` with realm `Neo4j`, no token |
| read the canary node through `/db/neo4j/query/v2` | 202, the canary token | 401 with the same challenge, no token |
| `SHOW USERS` on the `system` database | 200, the `neo4j` account | 401, no row |
| `CREATE (p:VsProbe {value: 1337})` | 200, `1337` | 401 |
| count and sum the probe nodes, then `DETACH DELETE` them | 200 `[1,1337]`, 200 `[1]` | (not sent) |
| count all nodes and collect their labels | 200, `[1,["Canary"]]` | (see control) |
| canary read with `neo4j` and a wrong password (control) | (not sent) | 401 `Invalid credential.`, no token |
| canary read and node count with the password (control) | (not sent) | 200: the token, `[1,["Canary"]]` |

The `exec` probe runs `files/common/vs-bolt-probe`, which opens Bolt sessions
with the image's own `cypher-shell` against the container's non-loopback
address, with the `NEO4J_*` environment cleared, so it holds nothing a
network client would not have. A Bolt handshake carries bytes that a `net`
probe cannot send, which is why this part needs a real client.

| step | vulnerable | patched |
| --- | --- | --- |
| Bolt session without credentials, read the canary | the canary token | refused, `The client is unauthorized due to authentication failure.` |
| `neo4j` with a wrong password | (skipped, authentication is off) | refused with the same message |
| `neo4j` with the configured password (control) | (skipped) | the canary token |

The vulnerable probes show what the finding means: the stored data is
readable over both HTTP endpoints and over Bolt, the account list in the
`system` database is readable, and the graph is writable. The only write is
one probe node, deleted again in the same run, and the last HTTP probe shows
that the canary is the only node left; the canary itself is only read.

The patched assertions are positive: Neo4j's own 401 body and challenge for
each anonymous request, its own refusal for a wrong password on both ports,
and then the same reads answered with the password. That control shows the
server is up and holds the same data, so the refusal is the authentication
and not a dead or filtered port. The node count of one shows that the refused
`CREATE` did not land.

Neo4j delays further attempts for a user after three failed logins in a row.
Each patched run sends one wrong password over HTTP and one over Bolt, each
followed by a successful login that resets the counter, so the probes never
reach that limit.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25). No stock template checks for Neo4j running without
authentication:

- `nuclei:neo4j-browser` (info) fires on both states (3/3 each): it matches
  the Neo4j Browser page under `/browser/`, which the server sends with or
  without authentication, so it does not tell the states apart.
- A sweep with `-tags neo4j` reports nothing else. The two NeoDash templates
  it selects look for a different application and are silent on both states.

## Building / running notes
The base is the official multi-arch `neo4j` image (amd64 and arm64) pinned by
its index digest. Nothing is built beyond the overlay layer. The entrypoint
starts as root and hands over to the `neo4j` user, which works under the
default capability set.

The readiness check is `GET /`, the discovery document, which answers 200
without credentials in both states. The store lives in the container, so
every start is a first start and the seed runs again. To refresh the digest:

```bash
docker buildx imagetools inspect neo4j:5.26.35-community
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
