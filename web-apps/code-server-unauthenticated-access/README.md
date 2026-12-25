# code-server-unauthenticated-access

> Config-axis target: one code-server image in both states, differing only by
> whether the server is started with `--auth none` (authentication off) or
> with `--auth password`.

## Design
Not a version bug. Both states run the official multi-arch
`codercom/code-server` image pinned by digest. Its entrypoint already binds
`0.0.0.0:8080` and opens `/home/coder`; the state only appends the auth mode:

| state | appended arguments | effect |
| --- | --- | --- |
| vulnerable | `--auth none` | the server logs `Authentication is disabled` and serves the workbench, the file resource endpoint and the remote connection to every client. |
| patched | `--auth password`, `PASSWORD` set in the environment | the image default mode. The server logs `Using password from $PASSWORD`; requests without the session cookie are redirected to `/login` or answered with 401. The password is fixed in the contract only so the control probe can present it. |

Run outside vulnsuite with no arguments, the image is in password mode with a
random password written to `~/.config/code-server/config.yaml`. The only
other change is the overlaid verify probe, `/usr/local/bin/vs-code-server-probe`.

## Verification
Two `http` probes and one `exec` probe (`vs-code-server-probe`, run by the
Node.js runtime and the `ws` module that code-server ships) act as a client
with no credentials. The exec probe connects to the container's non-loopback
address, as a remote client would.

| step | vulnerable | patched, no credentials | patched, after login (control) |
| --- | --- | --- | --- |
| `POST /login` with the password | not used | not used | 302 and a `code-server-session` cookie |
| `GET /` | 302 to `./?folder=/home/coder` | 302 to `./login` | 302 to `./?folder=/home/coder` |
| `GET /?folder=/home/coder` | 200, the workbench page with its `vscode-workbench-web-configuration` element | 302 to `./login?folder=/home/coder&to=` | 200, the workbench page |
| `GET /stable-<commit>/vscode-remote-resource?path=/etc/passwd` | 200, the file, with the `root` and `coder` entries | 401 `{"error":"Unauthorized"}` | 200, the file |
| WebSocket upgrade on `/stable-<commit>` | 101 | 401 | 101 |
| remote handshake, management connection | `ok` | not reached | `ok` |
| `remoteterminal` `$createProcess` and `$start` | `/bin/sh` runs; its output arrives as terminal data: `vs-code-server-1337` and `coder`, exit code 0 | not reached | same as vulnerable |

`vscode-remote-resource` is the endpoint the workbench uses to load files from
the server side, so the second row is an arbitrary file read as the service
user over plain HTTP. The last three rows are the path the integrated terminal
takes: the probe speaks the VS Code remote protocol over the WebSocket (the
`auth`, `sign`, `connectionType` handshake, then the IPC channel
`remoteterminal`) and asks the server to start
`/bin/sh -c 'echo vs-code-server-$((7*191)); id -un'`. The marker is computed
by the shell, so the printed `1337` shows that the command ran. The process
prints two lines and exits; it writes no file, and the probe confirms that no
such process is left. The server keeps its pty host helper process running
afterwards, as it does after any terminal use.

The probe takes the commit id from the workbench page when it is served. In
the anonymous patched run the page is not served, so it reads the id from the
installed `product.json` to send the same two requests and show that they are
refused. A patched `http` probe also checks that `/login` serves the login
page. No probe sends a wrong password: code-server limits failed logins to two
per minute, and a rate-limited server would refuse the control login as well.

## Detection
`custom-only`. nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:code-server-login` (panel) | 0/3 | 0/3 |

No installed template looks for a code-server without authentication.
`code-server-login` is a login panel detection, so it could only ever fire on
the patched state, and it misses this one because it requires the sentence
`Check the config file at ~/.config/code-server/config.yaml for the password.`
while a server whose password comes from `$PASSWORD` prints
`Password was set from $PASSWORD.` instead. With the matcher reduced to
`Please log in below.` it reports the patched state 3/3 and the vulnerable
state 0/3. The other templates that mention VS Code look for exposed
`.vscode` project files and do not apply.

A check for this finding is one `GET /?folder=/home/coder`: 200 with the
`vscode-workbench-web-configuration` element on the vulnerable state, a
redirect to `./login` on the patched one.

## Building / running notes
The image is about 1.4 GB uncompressed and starts in a few seconds; the
healthcheck polls `/healthz`, which answers without credentials in both
states.

The commit id in the two `vscode-remote-resource` probes belongs to this
release. After refreshing the digest, read the new one with:

```bash
docker run --rm --entrypoint sh codercom/code-server:<tag> -c \
  'grep "\"commit\"" /usr/lib/code-server/lib/vscode/product.json'
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
