# aria2-rpc-unauthenticated-access

> Config-axis target: one aria2 image in both states, differing only by
> whether the daemon's RPC interface is started without a secret (any client
> may call it) or with `--rpc-secret`.

## Design
Not a version bug. aria2's RPC interface is off by default, listens on
loopback when enabled, and has no authentication unless a secret is set.
`--rpc-listen-all` without `--rpc-secret` therefore hands the whole download
manager to whoever reaches port 6800. `aria2.addUri` takes per-download
options, among them `dir` and `out`, so the caller decides both what is
fetched and where the daemon writes it. `src/` builds one image that both
states run:

- `Dockerfile`: the multi-arch `debian:trixie-slim` image pinned by digest,
  with apt pointed at snapshot.debian.org at a fixed timestamp and the
  `aria2` package pinned to `1.37.0+debian-3`. `python3` comes from the same
  snapshot and is there only for the probe. The daemon runs as the
  unprivileged user `aria2` with `/srv/downloads` as its download directory.
- `vs-aria2-probe.py` is the verify probe, installed as
  `/usr/local/bin/vs-aria2-probe`.

The states differ only in the daemon's command line:

| state | command line | effect |
| --- | --- | --- |
| vulnerable | `aria2c --no-conf --enable-rpc --rpc-listen-all --rpc-listen-port=6800 --dir=/srv/downloads` | every RPC method answers any client. |
| patched | the same plus `--rpc-secret=<fixed token>` | every `aria2.*` method needs `token:<secret>` as its first parameter. The token is fixed in the contract only so the control probe can present it. |

The image's own default command enables RPC without `--rpc-listen-all`, so
run outside vulnsuite it listens on loopback only.

What the patched state does and does not cover, as observed on this release:

- `system.listMethods` and `system.listNotifications` answer without the
  token by design; they only name the methods. That is the control below.
- The secret is the only access control. A client holding it can still write
  anywhere the daemon's user can, which is what the token control shows.
- RPC stays plain HTTP here. The manual recommends `--rpc-secure` with a
  certificate when the port is exposed, so the token does not cross the
  network in clear text; that needs a PKI, which this target does not stand
  up.
- The older `--rpc-user` and `--rpc-passwd` options are deprecated by the
  manual in favour of the secret and are not used.

Because the daemon runs unprivileged, the file write reaches whatever the
`aria2` user can write. A daemon run as root, which is common, makes the same
call a write to any path on the host.

## Verification
Two `http` probes from outside, then one `exec` probe (`vs-aria2-probe`,
Python standard library only) that calls the RPC interface on the
container's non-loopback address:

| step | vulnerable | patched, no token | patched, with the token (control) |
| --- | --- | --- | --- |
| `system.listMethods` (control) | 200, the method list | 200, the method list | 200, the method list |
| `aria2.getVersion` | 200, `"version":"1.37.0"` | 400, `{"code":1,"message":"Unauthorized"}` | 200, `1.37.0` |
| `aria2.getGlobalOption` | 200, `dir` is `/srv/downloads` | 400, `Unauthorized` | 200, `/srv/downloads` |
| `aria2.addUri` with `dir=/tmp`, `out=vs-aria2-marker` | 200, a download id | 400, `Unauthorized` | 200, a download id |
| download status | `complete` | not reached | `complete` |
| loopback listener | one request, `User-Agent: aria2/1.37.0` | no request within 3 seconds | one request |
| `/tmp/vs-aria2-marker` | holds the canary, owned by `aria2` | absent | holds the canary |
| cleanup | result entry and marker removed, nothing left | nothing left | nothing left |

The probe starts an HTTP listener on a random loopback port inside the
container that serves a canary string made up for that run, and passes its
URL to `aria2.addUri`. The marker holding exactly that string shows that the
daemon fetched a URL chosen by the caller and wrote the response to a path
chosen by the caller, outside its download directory. The only write is that
one file in `/tmp`, which the probe deletes together with the download's
result entry; it then checks that nothing is left in `/tmp` or in
`/srv/downloads`. Nothing is fetched from outside the container, and no
cron, shell profile or SSH path is touched. `aria2.changeGlobalOption`,
`aria2.shutdown` and the torrent and metalink methods are not called.

The patched assertions are positive: aria2's own `Unauthorized` error for
each method, no request at the listener and no marker. The control then
presents the token and runs the same steps successfully, which shows the
daemon is up and fully working, so the refusals are the secret and not a
dead or filtered port.

## Detection
`custom-only`. The installed nuclei templates (v3.11.1, 2026-12-25) hold no
check for an aria2 RPC interface without a secret. The only template that
mentions aria2 is `nuclei:CVE-2023-39141`, a path traversal in the separate
webui-aria2 front end, which this target does not run; it was run three
times per state for completeness:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:CVE-2023-39141` | 0 / 3 | 0 / 3 |

A check for this finding is one POST to `/jsonrpc` calling
`aria2.getVersion` with no token: a `result` carrying `version` on the
vulnerable state, the `Unauthorized` error on the patched one.

## Building / running notes
The build installs from snapshot.debian.org, so it needs network access and
the package set cannot drift; apt still verifies the signed Release files.
The image is about 200 MB uncompressed. The daemon starts within a second
and keeps its session in memory only, so every start is a fresh instance
with an empty download list. To move to a newer package, change the base
digest, the snapshot timestamp and the pinned version together:

```bash
docker buildx imagetools inspect debian:trixie-slim
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
