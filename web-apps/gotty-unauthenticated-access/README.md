# gotty-unauthenticated-access

> Config-axis target: one GoTTY image in both states, differing only by
> whether the server is started with the `-c user:password` credential option.

## Design
Not a version bug. Both states run the same image, built in `src/` from the
GoTTY 1.11.0 release binary (the maintained `sorenisanerd/gotty` fork) on a
digest-pinned `debian:trixie-slim`, with the same writable shell command; the
state only adds the credential option:

| state | command | effect |
| --- | --- | --- |
| vulnerable | `gotty -w bash` | the image default command. The page, `/auth_token.js` and the `/ws` WebSocket are served to every client, and each socket gets its own `bash` as the user GoTTY runs as (root in this image). |
| patched | `gotty -w -c vsadmin:<password> bash` | every page request needs the HTTP Basic credential (401 with `WWW-Authenticate: Basic realm="GoTTY"` otherwise), and a WebSocket whose first message does not carry the matching token is closed before the command is started. The password is fixed in the contract only so the control probe can present it. |

`-w` makes the terminal writable. A GoTTY started without it is read-only, so
the credential, not `-w`, is the toggle here: both states keep `-w`.

## Verification
`http` probes and one `exec` probe (`vs-gotty-probe`, Perl core modules only,
which the base image ships) act as a network client. The exec probe connects
to the container's non-loopback address, as a remote client would.

| step | vulnerable | patched, no credentials | patched, with the credential (control) |
| --- | --- | --- | --- |
| `GET /` | 200, the terminal page | 401, `Basic realm="GoTTY"` | 200, the page |
| `GET /auth_token.js` | 200 `var gotty_auth_token = '';` | 401 | 200, the token is set |
| WebSocket upgrade on `/ws`, subprotocol `webtty` | 101 | 101 | 101 |
| first message `{"Arguments": "", "AuthToken": ...}` | GoTTY starts `bash`, the prompt arrives as an output message | GoTTY closes the socket, no command is started | same as vulnerable |
| input message with one line | the output message carries `vs-gotty-1337 root` | not reached | same as vulnerable |
| socket closed | GoTTY ends the shell it started | not reached | same as vulnerable |

The probe speaks the GoTTY protocol the page itself uses: it reads
`/auth_token.js`, upgrades `/ws`, sends the JSON start message, waits for the
first output message, then types `echo "vs-gotty-$((7 * 191)) $(id -un)"`.
The marker is computed by the shell, so the printed `1337` shows that the line
ran and is not the terminal echoing the input. The line writes no file and
opens no connection; closing the socket makes GoTTY end the shell, and the
probe confirms that no shell it caused is left.

Unlike the page, the `/ws` upgrade itself is not behind HTTP Basic in GoTTY:
the patched state still answers 101 to an anonymous client. The check is the
token in the first message, so the anonymous probe sends the start message
with the empty token it would have on the vulnerable state and expects the
socket to be closed with no output.

On the patched state two more `http` probes send `/auth_token.js` with a wrong
password (401) and with the right one (200, the token is returned), so the
refusal is shown to come from the credential check and not from a broken
server.

## Detection
`custom-only`. nuclei v3.11.1, 2026-12-25: no installed template names GoTTY.
One run per state of the `http/misconfiguration`, `http/exposed-panels`,
`http/technologies`, `http/exposures` and `http/default-logins` folders plus
the two other web terminal templates:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:gritty-unauth-terminal`, `nuclei:fastx3-gritty-unauth-rce` (another web terminal) | 0/1 | 0/1 |
| `nuclei:basic-auth-detect` (info) | 0/1 | 1/1 |
| `nuclei:http-missing-security-headers` (info) | 1/1 | 1/1 |

None of these reports an open terminal. A check for this finding is one
`GET /auth_token.js`: 200 with `var gotty_auth_token = '';` and
`Server: GoTTY` on the vulnerable state, 401 with
`WWW-Authenticate: Basic realm="GoTTY"` on the patched one. A check that wants
proof of the shell has to speak the WebSocket protocol as the probe does.

## Building / running notes
The image is about 160 MB and starts at once. The build downloads the release
tarball for the build architecture (amd64 or arm64) and checks it against
`src/SHA256SUMS`, which holds the two matching lines of the release's own
`SHA256SUMS` file. The build stage takes curl from snapshot.debian.org at a
fixed timestamp; the final stage installs no package. The healthcheck is a TCP
check on 8080 because `/` answers 401 on the patched state.

Refresh the pinned base digest with:

```bash
docker buildx imagetools inspect debian:<tag> | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
