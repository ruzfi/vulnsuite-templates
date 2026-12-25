# selenium-grid-unauthenticated-access

> Config-axis target: the official Selenium standalone image in both states,
> differing only by two environment variables: no router credentials
> (authentication off, the image default) or `SE_ROUTER_USERNAME` and
> `SE_ROUTER_PASSWORD` set (HTTP basic authentication on every request).

## Design
Not a version bug. A Selenium Grid hands a browser on the server to whoever
may call the WebDriver API, and it ships with no authentication; the project
documents that a Grid must not be reachable by untrusted clients. Both states
run the multi-arch `selenium/standalone-chromium` image pinned by digest
(Grid 4.55.0, Chromium and chromedriver 156), with the image's own start
script and configuration.

- vulnerable: the image as published. The start script passes no
  `--username` and `--password`, so the router serves `/status`, `/session`,
  the legacy `/wd/hub` paths and the `/ui/` console to anyone.
- patched: `SE_ROUTER_USERNAME` and `SE_ROUTER_PASSWORD` are set, which the
  start script turns into `--username` and `--password`. The server logs
  `Requiring authentication to connect` and answers every path with 401 and
  `WWW-Authenticate: Basic realm="selenium-server"` unless the request
  carries those credentials. The password is a long random string that is
  not in any scanner wordlist.

The only other file is `files/common/vs-selenium-probe`, the verify probe,
overlaid into both states.

What the patched state does and does not cover:

- It is one shared credential, not per-user access: a client that has it can
  still drive the browser, read files and run commands, which the control
  below shows. Network isolation remains the recommended protection.
- Basic authentication runs over plain HTTP here. The image supports TLS
  (`SE_ENABLE_TLS`), which this target does not turn on.
- The image also starts a VNC server (5900) and noVNC (7900) for watching
  sessions. The contract declares and publishes only 4444, so they are not
  part of the finding and are left at the image defaults in both states.

## Verification
An `http` probe asks for `/status` with no credentials, and an `exec` probe
(`vs-selenium-probe`, Python standard library only) uses the WebDriver API on
the container's non-loopback address as the same kind of client:

| step | vulnerable | patched, no credentials | patched, basic auth (control) |
| --- | --- | --- | --- |
| `GET /status` | 200, `ready` with one node | 401 basic challenge | 200, `ready` with one node |
| `POST /session` (headless Chromium) | 200, a session id | 401 | 200, a session id |
| navigate to `file:///etc/passwd`, `GET .../source` | the root and `seluser` entries | not reached | the root and `seluser` entries |
| `DELETE /session/<id>` | 200 | not reached | 200 |
| `POST /wd/hub/session` with a launch argument | 200, a session id | 401 | 200, a session id |
| `/tmp/vs-selenium-marker` | `vs-selenium-1337 by seluser` | absent after 4 seconds | `vs-selenium-1337 by seluser` |
| `DELETE /session/<id>` | 200 | not reached | 200 |
| after cleanup | no browser process, no marker | no browser process, no marker | no browser process, no marker |

The first session shows the local file read: the page source the Grid
returns contains the server's own `/etc/passwd`.

The second session shows command execution through browser options. Its
`goog:chromeOptions.args` carry `--utility-cmd-prefix`, a Chromium switch
that runs a wrapper command in front of every utility process. The wrapper
is `/bin/sh -c` with a one-line script that writes
`vs-selenium-<7 * 191> by <user>` to the marker file and then `exec`s the
real utility process, so the browser keeps working and the session can be
deleted normally. The marker content shows the command ran on the server:
the arithmetic was evaluated by the shell and the user is the one the Grid
runs as. The probe then removes the marker and waits until no Chromium or
chromedriver process is left. Nothing else is written and no network
request leaves the container. Chromium leaves a
`/tmp/org.chromium.Chromium.*` directory per session, as it does for any
WebDriver client.

The `binary` capability is not used: this image's node stereotype fixes
`goog:chromeOptions.binary` to `/usr/bin/chromium` and the node overrides
whatever a client sends, so a session that asks for another binary still
starts Chromium.

On patched the anonymous client sends the same requests; each gets the 401
challenge and no marker appears. Two more `http` probes show that a
`POST /session` from outside and a wrong password are refused the same way.
The control repeats the whole sequence with the configured credentials (and
an `http` probe does the same for `/status` from outside), which shows the
patched server is up and still starts browsers, so the refusals come from
authentication and not from a broken or filtered service.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `selenium-grid-exposure` (`/wd/hub/status`) | fires 3/3 | silent 3/3 |
| `selenium-grid` (`/ui/index.html`, info) | fires 3/3 | silent 3/3 |
| `selenium-exposure` (`/wd/hub`, Selenium 2/3 hub page) | silent | silent |
| `unauth-selenium-grid-console` (`/grid/console`, Grid 3) | silent | silent |
| `CVE-2022-28108` (version gate: 3.x and early 4.0 alphas) | silent | silent |

The last three look for pages or versions of older Selenium servers that
Grid 4 does not serve, so their silence is expected.

## Building / running notes
The image is about 1 GB compressed per architecture (tagged `heavy`); the
first run pulls it. The server needs about five seconds to start and a
session about two seconds; the probe waits up to 90 seconds for the node to
report ready and each `exec` probe has a 300 second budget. The healthcheck
is a TCP connect because the patched state answers every HTTP path with 401.
The node allows one session at a time, so a session left open by another
client makes the probe queue behind it. No `--shm-size` is needed for the
short headless sessions the probe opens.

To refresh the pinned digest:

```bash
docker buildx imagetools inspect selenium/standalone-chromium:4.55.0-20261212 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
