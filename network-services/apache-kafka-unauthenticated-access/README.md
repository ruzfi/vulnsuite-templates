# apache-kafka-unauthenticated-access

> Config-axis target: the same official `apache/kafka` image in both states,
> a single node in KRaft mode started from an overlaid `server.properties`.
> The vulnerable one has a PLAINTEXT listener and no authorizer; the patched
> one has SASL_PLAINTEXT listeners and the StandardAuthorizer.

## Design
Not a version bug. A Kafka broker started from the configuration it ships
with listens on a PLAINTEXT listener and has no authorizer, so whoever
reaches port 9092 is treated as `User:ANONYMOUS` and may do everything.
Both states overlay `/etc/kafka/vs/server.properties` and start through
`vs-kafka-start`, which writes the container's address into
`advertised.listeners`, puts the file where the image looks for a
user-supplied one (`/mnt/shared/config`) and then runs the image's own start
script. Both seed one topic, `vs-canary`, holding one marker message, so
there is data to read.

- `files/vulnerable/server.properties`: the file the image ships as its
  default, with only the advertised host changed.
- `files/patched/server.properties`: the same file with
  - the client listener and the controller listener switched to
    `SASL_PLAINTEXT` with the PLAIN mechanism (`sasl.enabled.mechanisms`,
    `sasl.mechanism.inter.broker.protocol`,
    `sasl.mechanism.controller.protocol` and one JAAS line per listener),
  - `authorizer.class.name=org.apache.kafka.metadata.authorizer.StandardAuthorizer`,
    `allow.everyone.if.no.acl.found=false` and `super.users=User:vs-admin`.

  Two users exist: `vs-admin` (the broker's own identity and the super user)
  and `vs-reader`, which the seed step grants `Read` and `Describe` on
  `vs-canary` and nothing else. The passwords are long random strings that
  are not in any scanner wordlist.

What the patched state does and does not cover, as observed on this release:

- A client that speaks plain Kafka to the SASL listener gets an answer to
  `ApiVersions` and to `SaslHandshake` only. Any other request before
  authentication makes the broker log `Unexpected Kafka request of type
  METADATA during SASL handshake` and close the connection without a reply.
- The controller listener (9093, not declared in the contract, reachable on
  the container network) is switched to SASL as well. Left on PLAINTEXT it
  would keep answering admin requests sent with `--bootstrap-controller`, and
  the broker would have to reach it as `User:ANONYMOUS`.
- With the authorizer on and `allow.everyone.if.no.acl.found=false`, an
  authenticated user can only do what an ACL grants. That is the difference
  between `vs-reader` and `vs-admin` in the table below.
- SASL/PLAIN over a plain TCP listener sends the password in clear text. It
  is used here because it needs no key material; a production deployment
  uses `SASL_SSL` (or mutual TLS), which needs a PKI this target does not
  stand up.

## Verification
Two `net` probes on 9092 speak the Kafka wire protocol directly (client id
`vs-probe`), and `vs-kafka-probe` (an `exec` probe,
`files/common/vs-kafka-probe`) runs the image's own command line tools, one
operation per client, against the container's non-loopback address.

| request | vulnerable | patched, no credentials | patched, `vs-reader` | patched, `vs-admin` (control) |
| --- | --- | --- | --- | --- |
| wire: `ApiVersions` v0 (control) | answered, error 0 | answered, error 0 | | |
| wire: `Metadata` v1 for `vs-canary` | broker address and the topic with its partition | connection closed, no bytes | | |
| wire: `SaslHandshake` v1, PLAIN | error 34, the listener does not do SASL | error 0, mechanisms `[PLAIN]` | | |
| wire: `SaslAuthenticate` with a wrong password | | error 58, `Authentication failed: Invalid username or password` | | |
| list topics | `vs-canary` | timed out | `vs-canary` | `vs-canary` |
| read `vs-canary` | the canary message | timed out | the canary message | the canary message |
| create topic `vs-probe` | created | timed out | not authorized | created |
| write `1337` to `vs-probe` | sent | timed out | not authorized | sent |
| read `vs-probe` | `1337` | timed out | not authorized | `1337` |
| delete topic `vs-probe` | deleted | timed out | no such topic | deleted |
| list topics again | `vs-canary` | timed out | `vs-canary` | `vs-canary` |
| quorum status on 9093 | leader is node 1 | timed out | authentication failed | leader is node 1 |

A fourth run on patched uses the `vs-reader` name with a wrong password and
gets `authentication failed` on every line.

The vulnerable probes show what the finding means: the topic list is
readable, stored messages are readable, and topics can be created, written
and deleted without credentials. The only writes are one scratch topic with
one message, removed again by the same run; the seeded canary is only read.
No ACL, configuration, consumer group offset or partition reassignment is
touched.

The Kafka clients do not report a dropped connection as an error of its own;
they retry until their timeout, which is why the credential-free column says
"timed out". The positive assertions for the patched state are the wire
probes (the broker's own `SaslHandshake` answer and its own authentication
error) and the `not authorized` answers given to `vs-reader`. The `vs-admin`
control runs the same commands successfully, which shows the broker is up,
holds the same data and is fully working, so the refusals are the
configuration and not a dead or filtered port.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:kafka-topics-list` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends a `Metadata` v0 request for all
  topics and matches `localhost` or an IPv4 address in the reply, which is
  the advertised broker address. On vulnerable it extracts the address and
  `vs-canary`. On patched the broker closes the connection without a reply.
  The template is an enumeration template with severity `info`; it is the
  only public one that tells the two states apart.
- No other template tagged `kafka` reported anything on either state.

## Building / running notes
The base is the official multi-arch `apache/kafka` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. The heap is capped at 256 MB (`KAFKA_HEAP_OPTS`);
the container uses about 370 MB. Every start is a fresh single-node cluster
(the log directory is inside the container) and the seed step runs again.
Each command line tool starts a JVM, so the `exec` probes take ten to forty
seconds each.

Advertised listener: a Kafka client only uses the address it was given for
the first connection. It then asks for the cluster metadata and reconnects
to the address the broker advertises, which here is the container's own IP
on port 9092. A scanner that sends single requests (nuclei, an nmap script,
the `net` probes above) works through any route, including the host port
that `-expose host` publishes. A full client (`kcat`, the Kafka command line
tools, a client library) needs to reach the container IP itself: run it on
the same Docker network, or on a host that routes to the container network
(a Linux Docker host, OrbStack). Through the published host port alone it
gets the metadata and then fails to connect to the advertised address.

To refresh the digest:

```bash
docker buildx imagetools inspect apache/kafka:4.4.0
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
