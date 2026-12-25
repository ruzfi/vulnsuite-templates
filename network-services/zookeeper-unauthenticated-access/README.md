# zookeeper-unauthenticated-access

> Config-axis target: the same official `zookeeper` image in both states,
> started from an overlaid `zoo.cfg`. The vulnerable one accepts anonymous
> sessions and whitelists every four-letter-word command; the patched one
> requires SASL for every session and keeps the four-letter words at the
> default.

## Design
Not a version bug. ZooKeeper accepts client sessions without authentication
out of the box, and a znode created without an explicit ACL is
`world:anyone:cdrwa`, so whoever reaches port 2181 can read and change the
tree. The four-letter-word commands are limited to `srvr` by default; many
deployments widen that list for monitoring, which also hands the server
environment and configuration to anyone. Both states overlay `/conf/zoo.cfg`
(the image's entrypoint only generates one when none exists) and seed one
canary znode, `/vs-canary`, so there is data to read.

- `files/vulnerable/zoo.cfg`: the file the image generates by default, plus
  `4lw.commands.whitelist=*`. No authentication setting. The AdminServer
  (HTTP, port 8080 inside the container) stays on, as the image ships it.
- `files/patched/zoo.cfg`: the same file without the whitelist line (so only
  `srvr` answers), with `admin.enableServer=false`, and with
  `authProvider.sasl=org.apache.zookeeper.server.auth.SASLAuthenticationProvider`,
  `sessionRequireClientSASLAuth=true` and `fips-mode=false`. The server logs
  in from `files/patched/server-jaas.conf` (one DIGEST-MD5 user, passed with
  `SERVER_JVMFLAGS=-Djava.security.auth.login.config=...`). The password is a
  long random string that is not in any scanner wordlist.

What the patched state does and does not cover, as observed on this release:

- `sessionRequireClientSASLAuth=true` is applied by the server as
  `enforce.auth.enabled=true` with `enforce.auth.schemes=sasl`. An anonymous
  client still completes the connect handshake, but its first request is
  answered with error -124 (`Session closed because client failed to
  authenticate`) and the connection is closed. No znode can be read or
  written without logging in.
- It is authentication, not authorization. ACLs are unchanged, so every
  authenticated user can still read and write every `world:anyone` znode;
  restricting that takes per-znode `sasl:` ACLs.
- `fips-mode=false` is needed because this release line refuses DIGEST-MD5
  while FIPS mode is on, which is its default. DIGEST-MD5 is the only SASL
  mechanism that works without external infrastructure, and it runs here over
  a plain TCP port. A production deployment uses Kerberos (GSSAPI) or mutual
  TLS (`enforce.auth.schemes=x509` on a `secureClientPort`) instead; both need
  a KDC or a PKI, which this target does not stand up.
- `srvr` still answers without credentials (version, mode, znode count). That
  is the documented default and is the control below.
- The AdminServer serves `/commands/environment` and
  `/commands/configuration` without credentials whatever the four-letter-word
  whitelist says, so the patched state turns it off. The contract does not
  declare port 8080; the probe checks it from inside the container.

The image's entrypoint drops to the `zookeeper` user before starting the
server, as it does in a stock deployment.

## Verification
Four-letter words are one command per connection, so each is its own `net`
probe on 2181. The sessions are opened by `vs-zk-probe` (an `exec` probe,
`files/common/vs-zk-probe`) with the image's own `zkCli.sh`, one command per
session, against the container's non-loopback address.

| request | vulnerable | patched, anonymous | patched, SASL login (control) |
| --- | --- | --- | --- |
| `srvr` (control) | version and `Mode: standalone` | version and `Mode: standalone` | |
| `envi` | the environment block (`zookeeper.version`, `host.name`, `java.version` ...) | `envi is not executed because it is not in the whitelist.` | |
| `conf` | `clientPort=2181`, `dataDir=/data/version-2` ... | `conf is not executed because it is not in the whitelist.` | |
| `stat` | version and the list of connected clients | `stat is not executed because it is not in the whitelist.` | |
| `get /vs-canary` | the canary value | `Session closed because client failed to authenticate` | the canary value |
| `create /vs-probe 1337` | `Created /vs-probe` | `Session closed ...` | `Created /vs-probe` |
| `get /vs-probe` | `1337` | `Session closed ...` | `1337` |
| `getAcl /vs-probe` | `'world,'anyone : cdrwa` | `Session closed ...` | `'world,'anyone : cdrwa` |
| `delete /vs-probe` | done | `Session closed ...` | done |
| `ls /` | `[vs-canary, zookeeper]` | `Session closed ...` | `[vs-canary, zookeeper]` |
| `GET :8080/commands/environment` | the environment is served | not listening | not listening |

The vulnerable probes show what the finding means: the server environment,
configuration and client list are readable, stored data is readable, and
znodes can be created and deleted without credentials. The only write is one
marker znode, removed again by the same run; the seeded canary is only read.
No `setAcl`, `reconfig`, `deleteall` or admin command is sent.

The patched assertions are positive: ZooKeeper's own whitelist refusal for
each four-letter word, and its own authentication error for every anonymous
session. The control then logs in with `files/patched/client-jaas.conf` and
runs the same commands successfully, which shows the server is up, holds the
same data and is fully working, so the refusals are the configuration and not
a dead or filtered port. Its final `ls /` shows that the anonymous `create`
did not land. The ACL line in the control is the "authentication, not
authorization" point from the Design section, stated by the server.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:exposed-zookeeper` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It tries two things: an `envi`
  four-letter word, looking for `zookeeper.version`, and a native connect
  handshake followed by `getChildren /`, looking for the `zookeeper` child
  in a reply longer than 70 bytes. The vulnerable state matches on the first.
  On patched, `envi` gets the whitelist refusal and the native request gets
  a connect reply and error -124 (61 bytes in all), so neither matches.
- No other template tagged `zookeeper` reported anything on either state.

## Building / running notes
The base is the official multi-arch `zookeeper` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. Every start is a fresh standalone server (the data
directory is inside the container) and the seed step runs again. `zkCli.sh`
starts a JVM per command, so each `exec` probe takes five to ten seconds. To
refresh the digest:

```bash
docker buildx imagetools inspect zookeeper:3.9.7
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
