# yapi-1.9.2-mock-script-rce

> Version-axis target: YApi installed from the `yapi-vendor` npm release, with
> a MongoDB sidecar. The two states are two consecutive npm releases; nothing
> else differs.

## Design
Every interface of a YApi project has a mock URL, `/mock/<project id><path>`,
that is served without a session. The "advanced mock" plugin lets a project
member attach a JavaScript snippet to an interface; the server runs it on
every request to the mock URL so that it can shape the answer (`mockJson`,
`resHeader`, `httpCode`, `delay`). Three defaults make this reachable for
anyone who can reach the web port:

1. Registration is open (`closeRegister` is not set by the installer or by
   `config_example.json`), so `POST /api/user/reg` gives a session.
2. Every account owns a private group and may create projects and interfaces
   in it, and may save a mock script for them
   (`POST /api/plugin/advmock/save`).
3. The vulnerable release evaluates the script with `vm.Script` in a
   `vm.createContext` built from an object of the server process. The script
   can walk from that object to the host `Function` constructor
   (`this.constructor.constructor`), get `process` and from there
   `child_process`.

`src/` builds the image:

- `Dockerfile`: the multi-arch `node:12.22.12-alpine3.15` image pinned by
  digest. `package.json` names exactly one dependency, `yapi-vendor` at the
  release under test, and `npm ci` installs it from the committed
  `package-lock.json`, which pins the release tarball and every dependency by
  integrity hash. The package is then moved to `/yapi/vendors` with
  `config.json` next to it, the layout `yapi-cli` creates. The release is
  used as published (it ships its prebuilt front end); nothing in it is
  changed. The server runs as the unprivileged user `node`.
- `config.json`: upstream's example with the database pointed at the sidecar
  and mail switched off. No `closeRegister`.
- `entrypoint.sh`: waits for MongoDB, runs upstream's `server/install.js` once
  (it creates the administrator `admin@admin.com` / `ymfe.org` and the
  indexes), then starts `server/app.js`.
- `vs-yapi-probe`, `vs-yapi-lib.js`: the verify probe.

No seed step: the flaw needs nothing but a fresh installation.

| state | `yapi-vendor` | mock script runs in |
| --- | --- | --- |
| vulnerable | 1.9.2 | a `vm` context inside the server process |
| patched | 1.10.1 | `safeify` (a pool of worker processes that evaluate the script with `vm2`) |

The patched state overlays `package.json` and `package-lock.json`
(`files/patched/`). Upstream tagged the fix as `v1.9.3`, but 1.9.3, 1.9.4 and
1.10.0 are no longer on the npm registry; 1.10.1 is the first release after
1.9.2 that can still be installed. On the server side the two tarballs
differ in the sandbox change (`server/utils/sandbox.js` is new,
`server/utils/commons.js` and the advanced mock plugin call it) and in a few
unrelated fixes: an ownership check in the user lookup, a follow list fix,
`strict: false` for the body parser, one more open API path and two swagger
import fixes. The lock files differ only where the release's manifest
does: `safeify` with its dependencies is added and `jsonpath-plus` is
replaced by `jsonpath`.

What the patched state does and does not show, stated plainly:

- The fixed releases set up their sandbox by creating a `safeify` cgroup
  under `/sys/fs/cgroup/cpu` and `/sys/fs/cgroup/memory`. In a container
  without extra privileges that tree is read-only, the setup fails and the
  mock request is answered with that error. So in the patched state no mock
  script runs at all, the harmless control script included. This is what the
  genuine release does in an ordinary container (upstream issue 2292
  describes it), and it is the reason the patched probe reports a refused
  sandbox setup instead of a script that ran and was contained. The patched
  state therefore proves that the script no longer reaches the in-process
  `vm`; it does not exercise `vm2` itself.
- The fix covers the mock script and the test assertion script. The
  project's pre-request and pre-response scripts used by the server-side
  test runner still run in a plain `vm` context in this release; that is a
  separate sink with its own target
  (`yapi-1.10.2-token-nosql-injection`) and it is not touched here.
- Registration stays open in both states. Closing it is the operator-side
  mitigation and not part of the release.

Dependencies with a version range in the release's manifest resolve to what
the registry offered when the lock file was generated (for example `vm2`
3.12.2 behind `safeify`).

## Verification
One `exec` probe, `vs-yapi-probe` (Node, standard library only), run inside
the container against `127.0.0.1:3000`. One line per step:

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /api/user/status` | `status: up` | `status: up` |
| register a new account with a random address | `register: open, role member` | `register: open, role member` |
| create a private project in the account's own group | `project: created` | `project: created` |
| add one `GET` interface | `interface: created` | `interface: created` |
| control: save `mockJson = { vs: 'control-' + (6 * 7) + ... }`, request the mock URL | `control: mock script ran` | `control: mock script not run, sandbox worker setup refused` |
| save the escaping script | `script: stored` | `script: stored` |
| request the mock URL without a session | `mock: vs-yapi-1337 as 1000 node in /yapi/vendors/server/app.js` | `mock: no marker, sandbox worker setup refused` |
| remove what the probe created | `cleanup: project deleted, group deleted, user deleted` | the same |

Everything up to the mock request uses only the session of the account the
probe has just registered. The administrator account is used for the cleanup
alone, because an ordinary account cannot delete itself.

The escaping script is
`this.constructor.constructor('return process')()`, then one
`child_process.execSync('id -u; id -un')`, and it puts three values into the
mock answer: `vs-yapi-<7*191>-<nonce>`, the output of `id`, and
`process.mainModule.filename`. The answer shows that the script ran outside
the `vm` context in the server process: the arithmetic was evaluated, the
command ran as the YApi user and the main module is the server's `app.js`.
Nothing is written and nothing else is executed. The nonce is new on every
run, so a stored answer cannot satisfy the probe.

On patched the same two scripts are stored and the same mock URL is
requested. The answer is YApi's error envelope carrying the `safeify` setup
failure, which the probe recognises by the cgroup path in the message; the
answer contains neither the control value nor the marker. Any other answer
is printed as `unexpected` and fails the probe.

## Detection
`detection: scanner`. nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:yapi-rce` | 3/3 | 0/3 |

The template walks the same path with its own script (it reads
`/etc/passwd` through `child_process`) and matches `root:.*:0:0:` in the
mock answer. It is tagged `intrusive`: every run leaves one user, one
project and one interface behind, in both states.

## Provenance
The flaw and the affected release are described in upstream issues 2099 and
2233 and in the vulhub environment `yapi/unacc` (MIT, vulhub), all listed in
`metadata.references` together with upstream's fix. No vulhub image,
Dockerfile or payload is used: the image is built from the npm releases as
described above and the probe was written for this target from YApi's
source.

## Building / running notes
The first build downloads about 430 npm packages; the image is about 410 MB
uncompressed and each state builds in a few minutes. `npm ci` runs with
`--ignore-scripts`; no dependency of the server needs a build step. Startup
takes well under a minute after MongoDB answers.

To regenerate a lock file, run
`npm install --package-lock-only --no-audit --no-fund` next to the
`package.json` in the pinned Node image (npm 6.14.16). That resolves the
ranged dependencies again, so review the diff.

MongoDB 4.0 is used because the release's `mongoose` driver predates later
server versions; `mongo:4.0.28` is published for amd64 and arm64. The YApi
log shows deprecation warnings from Node 12 and, on patched, one `EROFS`
error per mock request with a script; both are expected.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
