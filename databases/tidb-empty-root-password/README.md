# tidb-empty-root-password

> Config-axis target: the same official `pingcap/tidb` image in both states.
> The vulnerable state runs the server as shipped; the patched state sets a
> root password in the bootstrap SQL file.

## Design
Not a version bug. When a TiDB server bootstraps an empty store it creates a
single account, `root@'%'`, with an empty password and every privilege, and
the server listens on every interface on port 4000. Nothing asks the
operator for a password, so a server started as shipped serves the `root`
account to anyone who can reach 4000 until someone runs `ALTER USER`.

Both states run one `tidb-server` process with the embedded `unistore`
storage engine (`-store unistore`), so there is no PD and no TiKV. The SQL
layer, the bootstrap and the authentication code are the same as in a full
cluster.

- vulnerable: the bootstrap account is left as it is. `root@'%'` has an empty
  `authentication_string`.
- patched: the bootstrap SQL file ends with `ALTER USER 'root'@'%'
  IDENTIFIED BY ...`. The listen address, the port, the account, its
  privileges and the data are the same, so the only difference is that a
  client has to present the password. The password is a long random string
  that is not in any scanner wordlist.

Both states pass `-initialize-sql-file /etc/tidb/vs-init.sql`, which the
server runs once while it bootstraps the empty store and before it opens
port 4000. It creates the `vsdemo` database with one canary row in `canary`,
so there is real data to read in both states. The two files differ only by
the `ALTER USER` line.

TiDB keeps one `root@'%'` account and no `root@localhost`, so loopback and
remote clients are the same account.

## Verification
Each state has a `net` probe and an `exec` probe.

The `net` probe reads the server greeting and answers it with a
HandshakeResponse41 for user `root`, database `vsdemo`, plugin
`mysql_native_password` and a zero-length authentication response, which is
what a client sends when it has no password.

| step | vulnerable (empty password) | patched (password set) |
| --- | --- | --- |
| server greeting (control) | protocol 10, version `8.0.11-TiDB-v8.5.4`, plugin `mysql_native_password` | the same |
| HandshakeResponse41 with an empty authentication response | OK packet (sequence 2, header `0x00`, status autocommit) | ERR packet 1045, SQLSTATE 28000, `Access denied for user 'root'@'...' (using password: NO)` |
| `COM_QUERY` for the canary row on the same connection | a row with the canary token, then the closing EOF packet | (not sent, the session is not authenticated) |

The image ships no MySQL client, so the `exec` probe runs
`files/common/vs-tidb-probe`, a small script for the image's own Python 3
(standard library only) that speaks the client/server protocol over TCP
against the container's non-loopback address (read from `/etc/hosts`) and
computes the `mysql_native_password` scramble itself.

| step | vulnerable | patched |
| --- | --- | --- |
| connect as `root` without a password | `user=root@% version=8.0.11-TiDB-v8.5.4` | refused, error 1045 `using password: NO` |
| read the account's own row from `mysql.user` | `plugin=mysql_native_password password=empty super=Y file=Y grant=Y` | (not reached) |
| read `vsdemo.canary` | the canary token | (not reached) |
| connect with a wrong password | (skipped, no password exists) | refused, error 1045 `using password: YES` |
| connect with the configured password (control) | (skipped) | `user=root@% version=8.0.11-TiDB-v8.5.4`, `password=set super=Y file=Y grant=Y`, the canary token |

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
byte below 0x80. A password login needs a scramble computed from the
server's salt, so the credentialed control is in the `exec` probe.

## Detection
Run against both states, three times each (2026-12-25), nuclei v3.11.1:

- `nuclei:tidb-unauth` fires on the vulnerable state (3/3) and stays silent
  on the patched one (0/3). It replays a passwordless `root` login and
  matches the OK packet.
- `nuclei:mysql-empty-password` in its current upstream revision (the one
  that sends a truly empty password, merged upstream on 2026-12-08) fires on
  the vulnerable state (3/3) and stays silent on the patched one (0/3). The
  id is listed in `detected_by` for that revision.
- The older revision of the same template, as shipped in nuclei-templates
  v10.5.4, is silent on both states (0/3 each): it sends a single space as
  the password, which the server rejects for an account whose password is
  empty.
- `nuclei:mysql-default-login` (needs `-itags fuzz`) is silent on both
  states (0/3 each): none of the passwords it tries is accepted.
- `nuclei:tidb-native-password`, `nuclei:mysql-native-password`,
  `nuclei:mysql-detect` and `nuclei:mysql-info` (all info) fire on both
  states (3/3 each) and are not listed: they only read the greeting, which
  is the same in both states. The other `javascript/enumeration/mysql`
  templates are silent on both states.

The templates carry a fixed port (4000 or 3306) but keep a non-standard
input port, so with `-expose host` give them the published port as
`host:port`.

## Building / running notes
The base is the official multi-arch `pingcap/tidb` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. The store lives in `/tmp/tidb` inside the
container and is bootstrapped at each first start. Port 10080 is TiDB's
status API; it is the same in both states and no probe uses it. To refresh
the digest:

```bash
docker buildx imagetools inspect pingcap/tidb:v8.5.4
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
