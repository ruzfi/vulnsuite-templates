# redis-unauthenticated-access

> Config-axis target: the same official `redis` image in both states, started
> from an overlaid `redis.conf` that differs by one `requirepass` line.

## Design
Not a version bug. Redis has no password out of the box and relies on
protected mode and a loopback bind to stay private; a server becomes exposed
when an operator binds it to every interface and turns protected mode off
without setting a password. Both states overlay a four or five line
`redis.conf` at `/usr/local/etc/redis/redis.conf` and start
`redis-server` from it:

- `files/vulnerable/redis.conf`: `bind 0.0.0.0`, `protected-mode no`,
  `dir /data`, no `requirepass`. Every command is open to any client.
- `files/patched/redis.conf`: the same file plus `requirepass <password>`.
  The bind address, protected mode and the command set (including `CONFIG`)
  are left as they are, so the only difference is that a client has to
  authenticate first. The password is a long random string that is not in
  any scanner wordlist.

The image's entrypoint drops to the `redis` user (uid 999) before starting the
server, as it does in a stock deployment.

## Verification
One RESP connection to 6379 per state:

| request | vulnerable (no `requirepass`) | patched (`requirepass` set) |
| --- | --- | --- |
| `PING` | `+PONG` | `-NOAUTH Authentication required.` |
| `INFO server` | the server section (`redis_version`, `tcp_port:6379`) | `-NOAUTH`, no `redis_version` |
| `CONFIG GET dir` | `dir` = `/data` | `-NOAUTH`, no `/data` |
| `CONFIG GET requirepass` | `requirepass` = empty string | (not sent) |
| `SET vs:probe 1337` | `+OK` | `-NOAUTH` |
| `GET vs:probe`, then `DEL vs:probe` | `1337`, then `:1` | (see control) |
| `AUTH vs-wrong` (control) | (not sent) | `-WRONGPASS` |
| `AUTH <password>`, `PING`, `INFO server`, `CONFIG GET dir`, `GET vs:probe` (control) | (not sent) | `+OK`, `+PONG`, the server section, `/data`, nil |

The vulnerable probe shows the three things the finding means: data can be
read and written without a password (one canary key, deleted again in the same
connection), the server configuration is readable, and `CONFIG` answers, which
is the command family the well-known file-write attacks build on. It never
calls `CONFIG SET`, `SAVE`, `SLAVEOF` or `MODULE`, so nothing is written to
disk and no setting changes.

The patched assertions are positive: Redis's own `NOAUTH` error for each
command, a wrong password refused with `WRONGPASS`, and then the same commands
answered after `AUTH` with the right password. That control shows the server
is up and fully working, so the refusal is the password and not a dead or
filtered port. The final `GET` returning nil shows the unauthenticated `SET`
did not land.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:exposed-redis` fires on the vulnerable state (3/3) and stays silent
  on the patched one (0/3). It sends an inline `info` and looks for
  `redis_version`; the patched server answers `-NOAUTH`.
- `nuclei:redis-default-logins` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). On the vulnerable state it reports every
  candidate in its list, the empty password included, because a server
  without `requirepass` accepts any `AUTH`: the match means "no password is
  required", not that one of those passwords is set.
- `nuclei:redis-detect` is the opposite signal and is not listed in
  `detected_by`: it matches the `NOAUTH` reply, so it is silent on the
  vulnerable state and fires (info) on the patched one. `nuclei:redis-info`
  (info, enumeration) reads the version on the vulnerable state only.

## Building / running notes
The base is the official multi-arch `redis` image pinned by its index digest,
so the target runs natively on amd64 and arm64. Nothing is built beyond the
overlay layer. To refresh the digest:

```bash
docker buildx imagetools inspect redis:7.2.17
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
