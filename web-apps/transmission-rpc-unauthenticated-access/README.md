# transmission-rpc-unauthenticated-access

> Config-axis target: one Transmission daemon image in both states, differing
> only by whether the RPC interface and web UI answer anyone or require HTTP
> Basic credentials.

## Design
Not a version bug. Out of the box the daemon's RPC interface accepts
requests from loopback only (`rpc-whitelist`) and checks the `Host` header
(`rpc-host-whitelist`); authentication is off. Opening it to the network by
disabling both whitelists without turning `rpc-authentication-required` on
hands the whole client to whoever reaches port 9091. `session-set` takes
`script-torrent-done-filename`, the program the daemon runs when a torrent
completes, and `torrent-add` takes a torrent, so the caller decides both
what runs and when. `src/` builds one image that both states run:

- `Dockerfile`: the multi-arch `debian:trixie-slim` image pinned by digest,
  with apt pointed at snapshot.debian.org at a fixed timestamp and the
  `transmission-daemon` package pinned to `4.1.0~beta2+dfsg-3+deb13u2`, the
  build Debian 13 ships. `python3` comes from the same snapshot and is there
  only for the probe. The daemon runs as the package's unprivileged user
  `debian-transmission` with `/srv/downloads` as its download directory.
- `vs-transmission-start.sh` writes `settings.json` from two environment
  variables and starts the daemon in the foreground.
- `vs-transmission-probe.py` is the verify probe, installed as
  `/usr/local/bin/vs-transmission-probe`.

The states differ only in `TRANSMISSION_RPC_AUTH`:

| state | environment | `settings.json` | effect |
| --- | --- | --- | --- |
| vulnerable | `TRANSMISSION_RPC_AUTH=off` | `rpc-authentication-required: false` | the web UI and every RPC method answer any client. |
| patched | `TRANSMISSION_RPC_AUTH=required` | `rpc-authentication-required: true`, `rpc-username: admin`, a password generated at start | every request needs HTTP Basic credentials. |

Both states set `rpc-bind-address` to `0.0.0.0` and keep
`rpc-whitelist-enabled` and `rpc-host-whitelist-enabled` off, so the
password is the only thing that changes. The image's own defaults bind the
RPC port to loopback, so run outside vulnsuite it is not reachable from the
network.

The patched password is 24 random bytes read from `/dev/urandom` at every
start, written as hex to `/var/lib/vs-transmission/rpc-password` (mode 0600,
owned by the daemon's user) so the control probe can present it. It is in no
file of this repository. The daemon replaces the plain value in
`settings.json` with a salted hash when it starts.

Peer discovery is off in both states (`dht-enabled`, `lpd-enabled`,
`pex-enabled`, `utp-enabled` and `port-forwarding-enabled` are all false),
so the daemon has no way to find a peer on its own.

What the patched state does and does not cover, as observed on this build:

- The password is the only access control. A client holding it can still set
  the done script and add torrents, which is what the control below shows.
- RPC stays plain HTTP, so Basic credentials cross the network in clear
  text. A reverse proxy with TLS is the usual answer; this target does not
  stand one up.
- The whitelists stay off. Turning them back on is a second, independent
  layer and would hide the effect of the password in this target.
- Responses carry `Access-Control-Allow-Origin: *` in both states. That is a
  property of this build, not of the configuration, and not what this target
  is about.

Because the daemon runs unprivileged, the done script runs as
`debian-transmission`. A daemon run as root makes the same two calls a root
command.

## Verification
Two `http` probes from outside, then one `exec` probe
(`vs-transmission-probe`, Python standard library only) that talks to the
daemon on the container's non-loopback address with a foreign `Host` header:

| step | vulnerable | patched, no credentials | patched, with the password (control) |
| --- | --- | --- | --- |
| `GET /transmission/web/` | 200, the web UI | 401, `WWW-Authenticate: Basic realm="Transmission"` | 200, the web UI |
| `POST /transmission/rpc` without a session id | 409 and an `X-Transmission-Session-Id` | 401, no session id | 409 and a session id |
| `session-get` | 200, version `4.1.0-beta.2`, `download-dir` `/srv/downloads` | 401 | 200, the same |
| `session-set` of `script-torrent-done-enabled` and `script-torrent-done-filename` | 200 | 401 | 200 |
| `session-get` read-back | the done script is `/tmp/vs-transmission-done` | 401 | the same |
| `torrent-add` with inline `metainfo` | 200, torrent added | 401 | 200, torrent added |
| torrent | 100% done, 0 trackers, 0 peers | not reached | the same |
| `/tmp/vs-transmission-marker` | written by the done script as `debian-transmission`, holds the canary | absent | holds the canary |
| cleanup | torrent removed, settings restored, nothing left | nothing left | nothing left |

The 409 is Transmission's own CSRF handshake: the first request is refused
and told the session id to send. It is reached only after authentication,
so a 409 with a session id means the request was let in.

The probe stays offline. It writes a small payload file holding a canary
made up for that run into the download directory, builds the matching
single-file torrent in memory (no tracker, no web seed, `private` set) and
passes it to `torrent-add` as inline `metainfo`. The daemon checks the file
against the piece hash, finds the torrent complete and runs the done script
without connecting to anything; the `torrent-get` line confirms there was no
tracker and no peer. Nothing is fetched from outside the container.

The done script is a two-line shell script that the probe writes to
`/tmp/vs-transmission-done`. It writes the user it runs as, the torrent name
and the payload's content to the marker. The probe places the script and the
payload itself because it must not download anything; what the anonymous
client contributes is the two RPC calls that make the daemon run that path.
The marker holding the canary shows that the daemon executed the program
named over RPC for the torrent added over RPC. Afterwards the probe removes
the torrent, sets the two script settings back to what `session-get` first
returned, deletes the payload, the script and the marker, and checks that
`/tmp`, the download directory, the torrent list and the script settings are
as they were. `download-dir` and every other setting are left alone, and no
cron, shell profile or SSH path is touched.

The patched assertions are positive: Transmission's own 401 with its Basic
challenge for each request, no session id and no marker. The control then
presents the generated password and runs the same steps successfully, which
shows the daemon is up and fully working, so the refusals are the password
and not a dead or filtered port.

## Detection
`custom-only`. The installed nuclei templates (v3.11.1, 2026-12-25) hold no
check for a Transmission RPC interface that answers without credentials. Two
templates name Transmission, and both were run three times per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:transmission-dashboard` | 3 / 3 | 3 / 3 |
| `nuclei:CVE-2026-116748` | 3 / 3 | 0 / 3 |

`transmission-dashboard` is a product detection: it also matches on the
`Server: Transmission` header, which the 401 carries, so it fires on both
states and does not tell them apart. `CVE-2026-116748` checks a different
flaw, the CORS headers on the 409 handshake. Those headers are present in
both states of this build; the template is silent on the patched state only
because the 401 comes before the handshake, so it is not recorded as the
detection for this finding.

A check for this finding is two requests: a POST to `/transmission/rpc`
that returns 409 with `X-Transmission-Session-Id` and no `WWW-Authenticate`,
then `session-get` with that id returning `"result":"success"`. The patched
state answers the first with 401.

## Building / running notes
The build installs from snapshot.debian.org, so it needs network access and
the package set cannot drift; apt still verifies the signed Release files.
The image is about 215 MB uncompressed. The daemon starts within a second
and writes its configuration at every start, so every start is a fresh
instance with an empty torrent list and, in the patched state, a new
password. To read it:

```bash
docker exec <container> cat /var/lib/vs-transmission/rpc-password
```

To move to a newer package, change the base digest, the snapshot timestamp
and the pinned version together, and update the version the probe output is
matched against in `contract.yaml`:

```bash
docker buildx imagetools inspect debian:trixie-slim
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
