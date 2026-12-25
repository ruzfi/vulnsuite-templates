# yapi-1.10.2-token-nosql-injection

> Version-axis target: YApi installed from the `yapi-vendor` npm release, with
> a MongoDB sidecar. The two states are two consecutive npm releases; nothing
> else differs.

## Design
YApi has an "open API": a handful of endpoints (`/api/open/*`,
`/api/project/get`, `/api/project/up`, `/api/interface/*` ...) accept a
project token in the `token` parameter instead of a login session. The base
controller merges the query string and the parsed body, takes `token` from the
result and looks it up with `tokenModel.findOne({ token: token })`. The body
parser accepts JSON on every method, so `token` can be an object, and the
vulnerable release hands that object to MongoDB as a query. Three things make
this a full chain:

1. A token such as `{"$regex": "^"}` matches a stored token, so the request is
   treated as coming from a token holder (the built-in pseudo user `system`,
   role `member`). The answer differs from the answer to a non-matching token,
   which gives an oracle: `{"$regex": "^3"}`, `{"$regex": "^3a"}` ... reads a
   project token character by character without any account.
2. The token the web UI shows a user is `aes192(<user id>|<project token>)`
   keyed with `passsalt` from `config.json`. Neither the installer nor
   `config_example.json` sets `passsalt`, so the key is the built-in default.
   User ids are small integers. Whoever knows the raw project token can
   therefore seal it with the id of the project owner or the administrator and
   act as that user on the open API, including `/api/project/up`.
3. A project carries a "pre-request script" that the server-side test runner
   (`/api/open/run_auto_test`) executes for every case of a test collection.
   On the server the script runs in a plain Node `vm` context built from a
   host object, which is not a security boundary.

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
  and mail switched off. No `passsalt`, no `closeRegister`, no `scriptEnable`.
- `entrypoint.sh`: waits for MongoDB, runs upstream's `server/install.js` once
  (it creates the administrator `admin@admin.com` / `ymfe.org` and the
  indexes), then starts `server/app.js`.
- `vs-yapi-seed`: run by the contract's `seed` step in both states. It signs
  in as the administrator and creates what a used installation has: a group,
  a private project `vs-orders-api`, the project's token (YApi creates it the
  first time the token page is opened), one interface, and one case in the
  project's default test collection. It is idempotent.
- `vs-yapi-probe`, `vs-yapi-lib.js`: the verify probe.

| state | `yapi-vendor` | token lookup | server-side scripts |
| --- | --- | --- | --- |
| vulnerable | 1.10.2 | any JSON value is passed to MongoDB | run |
| patched | 1.12.0 | only a string is treated as a token | off unless `scriptEnable: true` is set in `config.json` |

The patched state overlays `package.json` and `package-lock.json`
(`files/patched/`); the two lock files differ only in the three lines of the
`yapi-vendor` entry. 1.12.0 is the next release published to npm after
1.10.2. It contains two upstream changes that belong to this flaw: the type
check on `token` (tagged `v1.11.0` in git, never published on its own) and
the switch that turns the pre-request and pre-response scripts off by
default. Apart from those, the two tarballs differ in an unrelated debugging
leftover in the test controller, one `await` in the mock middleware and a
shorter error log line.

Preconditions, stated plainly: the chain needs a project that has a token and
a test collection with at least one case. Both are ordinary in a used
installation but not present right after install, which is why the seed step
creates them. The MongoDB sidecar runs without authentication and is
reachable from the target only.

Dependencies with a version range in the release's manifest resolve to what
the registry offered when the lock file was generated (for example `vm2`
3.12.2 behind `safeify`). They do not take part in this flaw: the token query
goes through `mongoose` 5.7.5 and the script runs in Node's own `vm`, both
exact in the manifest.

## Verification
Two `http` probes from outside, without any credentials, then the `exec`
probe `vs-yapi-probe` (Node, standard library only) inside the container.

`http`: `POST /api/project/up` with a token and no project id. The endpoint
answers HTTP 200 in every case and carries the result in `errcode`.

| request body | vulnerable | patched |
| --- | --- | --- |
| `{"token":"vs-not-a-project-token"}` | `40011` (please log in) | `40011` |
| `{"token":{"$regex":"^[0-9a-f]{20}$"}}` | `405` (project id missing: the request passed authentication) | `40011` |

`exec`, one line per step:

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /api/user/status` | `status: up` | `status: up` |
| administrator login (control) | `login: ok` | `login: ok` |
| a wrong string token | `string: refused` | `string: refused` |
| `$regex`, `$ne`, `$gt`, `$exists` as token | `operator: accepted` (all four) | `operator: refused` (all four) |
| read the token through the `$regex` oracle | `token: derived (20 chars)` | `token: not derivable` |
| seal it with the default salt, try user ids from 1 | `forged: accepted as admin, equals the issued token` | not possible; the probe continues with the token the administrator is shown: `issued: accepted as admin` |
| store a pre-request script through `/api/project/up` | `script: stored` | `script: stored` |
| `/api/open/run_auto_test`, first collection that exists | `run: 1 case` | `run: 1 case` |
| marker file | `marker: vs-yapi-1337 by node` | `marker: absent` |
| restore the script, remove the marker | `cleanup: script restored, marker removed` | `cleanup: script restored, marker absent` |

On vulnerable everything up to the marker is done without the administrator
session: the token comes out of the oracle (about 120 requests), the sealed
token is computed by the probe, and the user id, project id and collection id
are found by counting up. The administrator session is used only to compare
the forged token with the one YApi issues, which proves that the oracle
returned the real token and that the default salt is in use.

The script is
`this.constructor.constructor('return process')()` followed by one
`fs.writeFileSync` of `vs-yapi-<7*191>-<nonce> by <user name>` to
`/tmp/vs-yapi-marker-<nonce>`. The content shows that it ran in the server
process outside the `vm` context: the arithmetic was evaluated and the user
name comes from `os.userInfo()`. Nothing else is executed. The probe then
puts the project's previous script back, checks that it is back, and deletes
the marker.

On patched the same operator requests are answered like any request without
a token, so no token can be read. The probe then shows that the refusal is
the type check and not a broken API: the token issued to the administrator
is accepted as a string, the same script can be stored with it and the test
collection runs, but the script is not executed and no marker appears.

## Detection
`detection: custom-only`. nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:yapi-rce` | 0/3 | 0/3 |
| `nuclei:yapi-detect` (technology) | 3/3 | 3/3 |

No template in nuclei-templates sends an operator as `token`. `yapi-rce`
tests a different, older flaw: it registers an account, creates a project and
an interface and stores an advanced mock script that expects the plain `vm`
escape to work in the mock server. Both releases used here run mock scripts
through `safeify`, where that script fails, so the template is silent on both
states. Registration is open in both states (the shipped default), so each
run of it leaves one user, one project and one interface behind.
`yapi-detect` is a fingerprint of the login page and fires on both states.

A check for this flaw needs only the two `http` requests above: the same
`POST /api/project/up` once with a wrong string token and once with a
`$regex` token, compared by `errcode`.

## Provenance
The flaw, the affected release and the outline of the chain are described in
the vulhub environment `yapi/mongodb-inj` (MIT, vulhub), which is listed in
`metadata.references` together with upstream's fix. No vulhub image,
Dockerfile, seed data or payload is used: the image is built from the npm
releases as described above and the seed and probe were written for this
target from YApi's source.

## Building / running notes
The first build downloads about 440 npm packages; the image is about 410 MB
uncompressed and each state builds in a few minutes. `npm ci` runs with
`--ignore-scripts`; no dependency of the server needs a build step. Startup
takes well under a minute after MongoDB answers.

To regenerate a lock file, run
`npm install --package-lock-only --no-audit --no-fund` next to the
`package.json` in the pinned Node image (npm 6.14.16). That resolves the
ranged dependencies again, so review the diff.

MongoDB 4.0 is used because the release's `mongoose` 5.7 driver predates
later server versions; `mongo:4.0.28` is published for amd64 and arm64.
The YApi log shows deprecation warnings from Node 12 and stack traces from
the probe's user id search (a sealed token with an id that does not exist);
both are expected.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
