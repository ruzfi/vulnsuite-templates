# node-red-unauthenticated-access

> Config-axis target: the official Node-RED 4.1.2 image in both states,
> differing only by whether `adminAuth` is set in `settings.js` (login
> required) or left commented out (no login, the shipped default).

## Design
Not a version bug. Node-RED protects the editor and the admin HTTP API only
when `settings.js` defines `adminAuth`. The settings file the project ships
has that block commented out, and the project's own security guide says the
editor is not secured by default.

Both states run the multi-arch `nodered/node-red:4.1.2` image pinned by
digest, with its own entrypoint, user (`node-red`) and the sample
`flows.json` it carries (one tab, "Flow 1", holding a comment node).

| state | `/data/settings.js` | effect |
| --- | --- | --- |
| vulnerable | none in the image, so Node-RED copies its stock settings file there on first start | no `adminAuth`. `GET /auth/login` answers `{}` (no login scheme) and every admin endpoint is served to any client. |
| patched | `files/patched/settings.js` | `adminAuth` of type `credentials` with one user, `vsadmin`, holding all permissions. Admin endpoints answer 401 with `WWW-Authenticate: Bearer realm="Users"` unless the request carries a token from `POST /auth/token`. |

`files/patched/settings.js` is the stock settings file of this release with
the `adminAuth` block uncommented, the sample user renamed to `vsadmin` and
the sample hash replaced by a bcrypt hash of a long random password that is
in no scanner wordlist (the sample hash in the stock file is the hash of
`password`). `diff` against
`/usr/src/node-red/node_modules/node-red/settings.js` in the image shows
only those eight lines.

`files/common/vs-nodered-probe` is the verify probe, overlaid in both states
as `/usr/local/bin/vs-nodered-probe`.

What the patched state does and does not cover:

- A logged-in administrator can still deploy an exec node, which the control
  below shows. Authentication limits who can run commands, it does not
  sandbox them.
- `adminAuth` covers the editor and the admin API. Routes created by HTTP In
  nodes and the dashboard are governed by `httpNodeAuth`, which neither state
  sets; the sample flow defines no such route.
- The login runs over plain HTTP here. Node-RED supports HTTPS and external
  authentication strategies, which this target does not turn on.

## Verification
`http` probes ask for the flow configuration with no credentials, and an
`exec` probe (`vs-nodered-probe`, Node.js standard library only) uses the
admin API on the container's non-loopback address as the same kind of client:

| step | vulnerable | patched, no credentials | patched, with a token (control) |
| --- | --- | --- | --- |
| `GET /settings` | 200, no user | 401 | 200, user `vsadmin` |
| `GET /flows` | 200, the deployed flows | 401 | 200, the deployed flows |
| `POST /flow` (inject once, exec, change) | 200, a flow id | 401 | 200, a flow id |
| `GET /context/flow/<id>/vs_out` | `vs-nodered-1337 by node-red` | not reached | same |
| `DELETE /flow/<id>` | 204 | not reached | 204 |
| `GET /flows` again | identical to the first reading | not reached | identical |
| `POST /auth/revoke` | not used | not used | 200 |

The flow the probe deploys is one tab with three nodes: an inject node that
fires once on deploy, an exec node running
`echo "vs-nodered-$((7 * 191)) by $(id -un)"`, and a change node that stores
the command's output in the tab's flow context, from where the probe reads
it over the admin API. The output shows the command ran on the server: the
arithmetic was evaluated by the shell and the user is the one Node-RED runs
as. The command writes no file and opens no connection, and the flow
registers no HTTP route. The probe then deletes the tab, which also discards
its context, and checks that `/flows` returns exactly what it returned
before.

Deploying makes Node-RED rewrite `flows.json` (same content afterwards) and,
the first time, create `flows_cred.json` and `.flows.json.backup` in `/data`,
as any deploy from the editor would.

On patched the anonymous client sends the same requests and each is refused
with 401, so no flow is created. Further `http` probes show from outside
that `GET /flows` and `POST /flow` are refused with the Bearer challenge,
that `/auth/login` now advertises the `credentials` scheme, and that a wrong
password is refused with 403 `invalid_grant`. The control repeats the whole
sequence with a token obtained for `vsadmin` and revokes the token at the
end. It shows the patched server is up and still runs exec nodes, so the
refusals come from authentication and not from a broken or disabled runtime.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `node-red-unauth` (`GET /flows`, high) | fires 3/3 | silent 3/3 |
| `nodered-default-login` (`admin` / `password`) | silent 3/3 | silent 3/3 |
| `node-red-detect` (title of `/`, info) | fires 3/3 | fires 3/3 |
| `favicon-detect` (Node-RED favicon hash, info) | fires 3/3 | fires 3/3 |

`node-red-unauth` matches a 200 JSON answer from `/flows` containing `"id"`,
`"type"` and `"wires"`, which the sample flow provides; the patched server
answers 401. `nodered-default-login` stays silent in both states: with no
`adminAuth` there is no token endpoint (`POST /auth/token` is a 404), and the
patched account is not `admin` / `password`. The two info templates identify
the product from the editor page and the favicon, which are served without
credentials in both states.

## Building / running notes
Nothing is built beyond the overlay layers. The image is about 850 MB
uncompressed and Node-RED starts in a few seconds; the healthcheck polls `/`,
the editor page, which answers 200 without credentials in both states.
`/data` is a volume in the image, so each run starts from the image's
content.

To refresh the pinned digest:

```bash
docker buildx imagetools inspect nodered/node-red:4.1.2 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
