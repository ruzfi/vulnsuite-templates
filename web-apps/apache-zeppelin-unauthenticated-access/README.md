# apache-zeppelin-unauthenticated-access

> Config-axis target: one Apache Zeppelin 0.12.0 build in both states,
> differing only by whether `conf/shiro.ini` exists (login required) or not
> (anonymous access, the distribution default).

## Design
Not a version bug. Zeppelin decides at startup whether to authenticate: with
no `conf/shiro.ini` it runs in anonymous mode and treats every client as the
user `anonymous`, who may create notes and run paragraphs with any
interpreter, including `%sh`. The project documents this default and
recommends setting up Apache Shiro.

`src/` builds the genuine software:

- `Dockerfile`: the multi-arch `eclipse-temurin:11-jre-jammy` image pinned by
  digest. It downloads the upstream `zeppelin-0.12.0-bin-netinst.tgz` from
  archive.apache.org, checks it against `SHA256SUMS` and unpacks it as
  shipped (the netinst distribution includes the `sh` interpreter). No
  packages are installed. The server runs in the foreground
  (`bin/zeppelin.sh`) as the unprivileged user `zeppelin`.
- `conf/zeppelin-env.sh` sets `ZEPPELIN_ADDR=0.0.0.0`. The distribution binds
  to 127.0.0.1 unless told otherwise, so an instance that is reachable from
  the network always carries this change; the official container image sets
  the same variable.
- `vs-zeppelin-probe` is the verify probe, installed as
  `/usr/local/bin/vs-zeppelin-probe`.

The states:

| state | conf/ | effect |
| --- | --- | --- |
| vulnerable | as shipped plus `zeppelin-env.sh` | no `shiro.ini`, so the server starts in anonymous mode. `GET /api/security/ticket` reports the principal `anonymous` and the whole REST API and the WebSocket are open. |
| patched | the same plus `files/patched/shiro.ini` | Shiro form authentication. Every path except `/api/version` and `/api/cluster/address` needs a logged-in session; unauthenticated API calls are answered with a 302 to `/api/login`. |

`files/patched/shiro.ini` is the distribution's `shiro.ini.template` with
the comments and the commented-out realm samples removed and the sample
accounts (`user1 = password2` and so on) replaced by a single account,
`vsoperator`, with a long random password that is not in any scanner
wordlist. The `[main]`, `[roles]` and `[urls]` settings are the template's.

What the patched state does and does not cover:

- In this release anonymous mode is derived from the absence of `shiro.ini`;
  the `zeppelin.anonymous.allowed` property of older releases no longer
  exists, so adding the file is the whole change.
- A logged-in user can still run `%sh` paragraphs, which the control below
  shows. Authentication limits who can run code, it does not sandbox it.
- The password is stored in plain text in `shiro.ini` and the login runs
  over plain HTTP here. Zeppelin supports hashed passwords, external realms
  and TLS, which this target does not turn on.

## Verification
An `http` probe asks for the note list with no credentials, and an `exec`
probe (`vs-zeppelin-probe`, bash and curl) uses the REST API on the
container's non-loopback address as the same kind of client:

| step | vulnerable | patched, no credentials | patched, logged in (control) |
| --- | --- | --- | --- |
| `GET /api/security/ticket` | 200, principal `anonymous` | 302 to `/api/login` | 200, principal `vsoperator` |
| `GET /api/notebook` | 200, the note list | 302 to `/api/login` | 200, the note list |
| `POST /api/notebook` | 200, a note id | 302 to `/api/login` | 200, a note id |
| `POST /api/notebook/<note>/paragraph` (`%sh` text) | 200, a paragraph id | not reached | 200, a paragraph id |
| `POST /api/notebook/run/<note>/<paragraph>` | 200 `SUCCESS`, output `vs-zeppelin-1337 by zeppelin` | not reached | same |
| interpreter process under the server | one new process appears | none appears | one new process appears |
| `PUT /api/interpreter/setting/restart/sh` | 200, the process exits | not reached | 200, the process exits |
| `DELETE /api/notebook/<note>` | 200, the note list is back to its previous length | not reached | same |

The paragraph is `echo "vs-zeppelin-$((7 * 191)) by $(id -un)"`. The output
shows the command ran on the server: the arithmetic was evaluated by the
shell and the user is the one Zeppelin runs as. Nothing else is executed, no
file is written by the command and no network request leaves the container.
The probe then restarts the `sh` interpreter setting, which stops the
interpreter process the run started, deletes its note and checks that the
note list has its previous length and that no interpreter process is left.

On patched the anonymous client sends the same requests; each is redirected
to the login URL, no note is created and no interpreter process appears.
Further `http` probes show from outside that `GET` and `POST /api/notebook`
are redirected, that a wrong password is refused with 403 and that the
configured account can log in. The control repeats the whole sequence after
logging in through `POST /api/login` (session cookie), which shows the
patched server is up and still runs `%sh` paragraphs, so the refusals come
from authentication and not from a broken or disabled interpreter.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `apache-zeppelin-unauth` (`/api/security/ticket`) | fires 3/3 | silent 3/3 |
| `apache-zeppelin-detect` (title of `/`, info) | silent | silent |

`apache-zeppelin-unauth` matches the `anonymous` ticket, which the patched
server replaces with the redirect to `/api/login`. `apache-zeppelin-detect`
looks for a `<title>` element with an `ng-bind` attribute; this release
serves a plain `<title>Zeppelin</title>`, so it stays silent in both states.

## Building / running notes
The build downloads the 528 MB netinst tarball from archive.apache.org, which
can be slow; the image is about 1.5 GB uncompressed. Both states share every
layer up to the `conf/` copy, so the download happens once. The server needs
about 15 seconds to start; the healthcheck polls `/api/version`, which
answers without credentials in both states. The first `%sh` run starts the
interpreter JVM and takes a few seconds; each `exec` probe has a 180 second
budget.

To refresh the pinned base digest:

```bash
docker buildx imagetools inspect eclipse-temurin:11-jre-jammy | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
