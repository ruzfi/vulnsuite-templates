# memcached-unauthenticated-access

> Config-axis target: the same official `memcached` image in both states,
> started without authentication (the default) or with `--auth-file`.

## Design
Not a version bug. memcached has no authentication out of the box and, since
the official image passes no `-l`, listens on every interface. Anyone who can
reach port 11211 can use the whole command set. Both states run the same
pinned image and differ only in the command line:

- vulnerable: `memcached`, exactly what the image starts by default. No
  authentication on either the ASCII or the binary protocol.
- patched: `memcached --auth-file=/etc/memcached/auth`, memcached's ASCII
  protocol authentication. The overlaid `files/patched/auth`
  holds one `user:password` line. The listener, the port and the command set
  are left as they are, so the only difference is that a connection has to
  authenticate first. The password is a long random string that is not in any
  scanner wordlist.

`--auth-file` was chosen over SASL (`-S`) because it is the smallest change
the image supports: one flag and one file, with no SASL database to create.
With `--auth-file` set the server also stops answering the binary protocol,
so there is no second unauthenticated way in. UDP is off by default in this
release line (`udpport 0`) in both states.

The server runs as the image's `memcache` user (uid 11211), as it does in a
stock deployment.

## Verification
ASCII protocol dialogues on 11211:

| request | vulnerable (no auth) | patched (`--auth-file`) |
| --- | --- | --- |
| `version` | `VERSION 1.6.47` | `CLIENT_ERROR unauthenticated` |
| `stats settings` | the settings, with `auth_enabled_sasl no` and `auth_enabled_ascii no` | `CLIENT_ERROR unauthenticated`, no `STAT` line |
| `set vs_probe 0 0 4` / `1337` | `STORED` | `CLIENT_ERROR bad authentication token format` (see below) |
| `lru_crawler metadump all` | the key listing, with `key=vs_probe` | `CLIENT_ERROR unauthenticated` |
| `get vs_probe` | `VALUE vs_probe 0 4`, `1337` | `CLIENT_ERROR unauthenticated` |
| `delete vs_probe`, then `get vs_probe` | `DELETED`, then an empty `END` | `CLIENT_ERROR unauthenticated` |
| `set` with a wrong password (control) | (not sent) | `CLIENT_ERROR authentication failure` |
| `set` with the right credentials, then `version`, `stats settings`, `get vs_probe` (control, second connection) | (not sent) | `STORED`, `VERSION 1.6.47`, the settings with `auth_enabled_ascii /etc/memcached/auth`, an empty `END` |

The vulnerable probe shows what the finding means: the server statistics and
settings are readable, the keys can be listed, and data can be written, read
and deleted without credentials. It touches one canary key and removes it in
the same connection. It never sends `flush_all`, `shutdown` or `verbosity`,
so no other data and no setting changes.

On a server with ASCII authentication, the first `set` on a connection is the
login: its data block is read as `user password` and nothing is stored. That
is why the unauthenticated `set` of the canary is answered with
`bad authentication token format` (its value has no space) instead of
`unauthenticated`. The patched assertions are positive: memcached's own
refusal for every command, a wrong password refused with
`authentication failure` (after which the server closes the connection, so the
control uses a second one), and then the same commands answered after a
correct login. That control shows the server is up and fully working, so the
refusal is authentication and not a dead or filtered port. The final empty
`get` results show that neither the unauthenticated `set` nor the login
itself left a key behind.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:memcached-stats` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends `stats` and looks for a `STAT `
  line; the patched server answers `CLIENT_ERROR unauthenticated`.
- No other template under `network/` or `javascript/` tagged `memcached`
  reported anything on either state.

## Building / running notes
The base is the official multi-arch `memcached` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer of the patched state. To refresh the digest:

```bash
docker buildx imagetools inspect memcached:1.6.47
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
