# ttyd-unauthenticated-access

> Config-axis target: one ttyd image in both states, differing only by
> whether the server is started with the `-c user:password` credential option.

## Design
Not a version bug. Both states run the official multi-arch `tsl0922/ttyd`
image pinned by digest, with the same writable shell command; the state only
adds the credential option:

| state | command | effect |
| --- | --- | --- |
| vulnerable | `ttyd -W bash` | the image default command. The page, `/token` and the `/ws` WebSocket are served to every client, and each socket gets its own `bash` as the user ttyd runs as (root in this image). |
| patched | `ttyd -W -c vsadmin:<password> bash` | every HTTP request needs the HTTP Basic credential (401 with `WWW-Authenticate: Basic realm="ttyd"` otherwise), a WebSocket upgrade without it is dropped, and the first socket message must carry the matching token. The password is fixed in the contract only so the control probe can present it. |

`-W` makes the terminal writable. Since ttyd 1.7.4 a terminal started without
it is read-only, so the credential, not `-W`, is the toggle here: both states
keep `-W`. The only other change is the overlaid verify probe,
`/usr/local/bin/vs-ttyd-probe`.

## Verification
`http` probes and one `exec` probe (`vs-ttyd-probe`, Perl core modules only,
which the image ships) act as a network client. The exec probe connects to the
container's non-loopback address, as a remote client would.

| step | vulnerable | patched, no credentials | patched, with the credential (control) |
| --- | --- | --- | --- |
| `GET /` | 200, the `ttyd - Terminal` page | 401, `Basic realm="ttyd"` | 200, the page |
| `GET /token` | 200 `{"token": ""}` | 401 | 200, the token is set |
| WebSocket upgrade on `/ws`, subprotocol `tty` | 101 | the connection is closed without a response | 101 |
| first message `{"AuthToken": ..., "columns", "rows"}` | ttyd starts `bash`, the prompt arrives as an output frame | not reached | same as vulnerable |
| input frame with one line | the output frame carries `vs-ttyd-1337 root` | not reached | same as vulnerable |
| socket closed | ttyd ends the shell it started | not reached | same as vulnerable |

The probe speaks the ttyd protocol the page itself uses: it reads `/token`,
upgrades `/ws`, sends the JSON start message, waits for the first output
frame, then types `echo "vs-ttyd-$((7 * 191)) $(id -un)"`. The marker is
computed by the shell, so the printed `1337` shows that the line ran and is
not the terminal echoing the input. The line writes no file and opens no
connection; closing the socket makes ttyd send SIGHUP to the shell, and the
probe confirms that no shell it caused is left.

On the patched state two more `http` probes send `/token` with a wrong
password (401) and with the right one (200, the token is returned), so the
refusal is shown to come from the credential check and not from a broken
server.

## Detection
`custom-only`. nuclei v3.11.1, 2026-12-25: no installed template names ttyd.
One run per state of the `http/misconfiguration`, `http/exposed-panels`,
`http/technologies`, `http/exposures` and `http/default-logins` folders plus
the two other web terminal templates:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:gritty-unauth-terminal`, `nuclei:fastx3-gritty-unauth-rce` (another web terminal) | 0/1 | 0/1 |
| `nuclei:basic-auth-detect` (info) | 0/1 | 1/1 |
| `nuclei:fingerprinthub-web-fingerprints:dfe-scada` (info, a wrong product match) | 1/1 | 0/1 |
| `nuclei:http-missing-security-headers` (info) | 1/1 | 1/1 |

None of these reports an open terminal. A check for this finding is one
`GET /token`: 200 with `{"token": ""}` on the vulnerable state, 401 with
`WWW-Authenticate: Basic realm="ttyd"` on the patched one. A check that wants
proof of the shell has to speak the WebSocket protocol as the probe does.

## Building / running notes
The image is about 100 MB and starts at once. The healthcheck is a TCP check
on 7681 because `/` answers 401 on the patched state.

Refresh the pinned digest with:

```bash
docker buildx imagetools inspect tsl0922/ttyd:<tag> | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
