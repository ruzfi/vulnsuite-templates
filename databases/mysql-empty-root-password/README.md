# mysql-empty-root-password

> Config-axis target: the same official `mysql` image in both states. The
> vulnerable state sets `MYSQL_ALLOW_EMPTY_PASSWORD=yes`; the patched state
> sets `MYSQL_ROOT_PASSWORD` instead.

## Design
Not a version bug. The official image refuses to initialise a data directory
unless one of `MYSQL_ROOT_PASSWORD`, `MYSQL_ALLOW_EMPTY_PASSWORD` or
`MYSQL_RANDOM_ROOT_PASSWORD` is set. With `MYSQL_ALLOW_EMPTY_PASSWORD` its
entrypoint creates `root@localhost` and `root@'%'` (`MYSQL_ROOT_HOST`
defaults to `%`) with an empty password and `GRANT ALL ... WITH GRANT
OPTION`, and the server listens on every interface, so a container started
that way serves the `root` account to anyone who can reach 3306.

- vulnerable: `MYSQL_ALLOW_EMPTY_PASSWORD=yes`. Both root accounts have an
  empty `authentication_string`.
- patched: `MYSQL_ROOT_PASSWORD` is set, so the entrypoint creates the same
  two accounts with that password. The listen address, the port, the
  `root@'%'` account, its privileges and the data are the same, so the only
  difference is that a client has to present the password. The password is a
  long random string that is not in any scanner wordlist.

Both states overlay `files/common/vs-seed.sql` into
`/docker-entrypoint-initdb.d/`, which the entrypoint runs once against the
empty data directory. It creates the `vsdemo` database with one canary row in
`canary`, so there is real data to read in both states. The server runs as
the `mysql` operating system user, as it does in a stock deployment.

The image sets `skip-name-resolve`, so `root@localhost` only matches the Unix
socket and every TCP client, loopback included, is `root@'%'`. No probe goes
through the socket.

## Verification
Each state has a `net` probe and an `exec` probe.

The `net` probe reads the server greeting and answers it with a
HandshakeResponse41 for user `root`, database `vsdemo`, plugin
`caching_sha2_password` and a zero-length authentication response, which is
what a client sends when it has no password.

| step | vulnerable (empty password) | patched (password set) |
| --- | --- | --- |
| server greeting (control) | protocol 10, version 8.4.13, plugin `caching_sha2_password` | the same |
| HandshakeResponse41 with an empty authentication response | OK packet (sequence 2, header `0x00`, status autocommit) | ERR packet 1045, SQLSTATE 28000, `Access denied for user 'root'@'...' (using password: NO)` |
| `COM_QUERY` for the canary row on the same connection | a row with the canary token, then the closing EOF packet | (not sent, the session is not authenticated) |

The `exec` probe runs `files/common/vs-mysql-probe` with the image's own
`mysql` client over TCP against the container's non-loopback address (read
from `/etc/hosts`), with `--no-defaults` and the `MYSQL_*` client variables
cleared.

| step | vulnerable | patched |
| --- | --- | --- |
| connect as `root` without a password | `user=root@% version=8.4.13` | refused, error 1045 `using password: NO` |
| read the account's own row from `mysql.user` | `plugin=caching_sha2_password password=empty super=Y file=Y grant=Y` | (not reached) |
| read `vsdemo.canary` | the canary token | (not reached) |
| connect with a wrong password | (skipped, no password exists) | refused, error 1045 `using password: YES` |
| connect with the configured password (control) | (skipped) | `user=root@% version=8.4.13`, `password=set super=Y file=Y grant=Y`, the canary token |

The vulnerable probes show what the finding means: an administrative session
with no credentials and stored data read through it. They only run `SELECT`
statements; nothing is written and the seeded canary is only read.

The patched assertions are positive: the server's own `Access denied` reply
at the wire level and for a wrong password, and then the same reads answered
for the right password. That control shows the server is up, holds the same
data and the same `root@'%'` account, so the refusal is the password and not
a dead or filtered port.

The login and query packets fit a `net` probe because an empty password
needs no scramble and the chosen capability flags (`0x00080209`) keep every
byte below 0x80. A password login needs a computed scramble and TLS or RSA
for `caching_sha2_password`, so the credentialed control is in the `exec`
probe.

## Detection
Run against both states, three times each (2026-12-25), nuclei v3.11.1:

- `nuclei:mysql-empty-password` in its current upstream revision (the one
  that sends a truly empty password, merged upstream on 2026-12-08) fires on
  the vulnerable state (3/3) and stays silent on the patched one (0/3). It
  logs in as `root` and then `anonymous` with an empty password. The id is
  listed in `detected_by` for that revision.
- The older revision of the same template, as shipped in nuclei-templates
  v10.5.4, is silent on both states (0/3 each): it sends a single space as
  the password, which the server rejects for an account whose password is
  empty.
- `nuclei:mysql-default-login` (needs `-itags fuzz`) is silent on both
  states (0/3 each): none of the passwords it tries is accepted.
- `nuclei:mysql-info` (info) fires on both states (3/3 each) and is not
  listed: it only says a MySQL server is there. The other
  `javascript/enumeration/mysql` templates are silent on both states.
- `nuclei:mysql-detect` and `nuclei:mysql-native-password` are silent on
  both states (0/3 each): both look for the string `mysql` in the greeting,
  and this server announces `caching_sha2_password`.
- nmap 7.993 `mysql-empty-password` (forced with `--script
  +mysql-empty-password`, the published port is not 3306) reports nothing on
  either state (0/3 each), so it is not listed.

The nuclei templates carry a fixed port argument but keep a non-standard
input port, so with `-expose host` give them the published port as
`host:port`.

## Building / running notes
The base is the official multi-arch `mysql` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. The first start initialises the data directory on
a socket-only temporary server (`--skip-networking`) and then restarts, so
port 3306 opens only once the seed has run. To
refresh the digest:

```bash
docker buildx imagetools inspect mysql:8.4.13
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
