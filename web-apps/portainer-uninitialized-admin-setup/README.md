# portainer-uninitialized-admin-setup

> Config-axis target: the official Portainer CE 2.11.1 image under a
> restart-always loop in both states, differing only by the
> `--admin-password` argument that creates the administrator at boot.

## Design
Not a version bug. A fresh Portainer has no users, and until the first
administrator exists `POST /api/users/admin/init` accepts a name and a
password from anyone and creates that administrator. An instance published
before somebody finished the setup page therefore belongs to the first
caller.

Portainer limits that window: a timer started at boot checks after five
minutes whether an administrator exists. The delay is a constant, with no
flag to change or disable it in any release looked at (1.23.2 up to
2.45.6). What happens when it fires depends on the release:

- up to 2.11.1 (checked in the source of 1.23.2, 2.1.1, 2.5.0, 2.9.3 and
  2.11.1, and observed on 2.1.1 and 2.11.1) the process logs "No
  administrator account was created" and exits with status 1;
- 2.13.1 and later keep running and answer every `/api` request with 303 and
  `redirect-reason: AdminInitTimeout` until the next restart.

The documented install command runs Portainer with `--restart=always`, so on
the releases that exit, Docker starts the process again, the data directory
is still empty and the timer starts over: the setup stays open for as long as
nobody completes it. That deployment is what this target reproduces, on
2.11.1, the newest release whose source was confirmed to exit. A vulnsuite
contract cannot set a restart policy, so `src/Dockerfile` adds a static
busybox binary and a six-line loop (`vs-restart-always`) to the upstream
image and makes the loop the entrypoint: it starts `/portainer` with the
container arguments and starts it again whenever it exits. Portainer itself
is the unmodified upstream binary and assets; both `FROM` images are pinned
by digest and nothing is downloaded during the build.

Both states use that one image with an empty data directory and no
environment attached. The Docker socket is not mounted and no `-H` endpoint
is given: Portainer starts and serves its API without one, and nothing on the
host is exposed through the target.

- vulnerable: no arguments. No administrator exists; every five minutes
  Portainer exits and the loop brings it back about one second later, still
  uninitialised (measured: 404 on the check until 5:00, connection refused
  for 1.2 s, then 404 again).
- patched: `--admin-password=<bcrypt hash>`, the documented way to provision
  the administrator non-interactively. Portainer creates the `admin` user
  before it listens, so the setup endpoint answers 409 and the timer finds an
  administrator and never fires. The password behind the hash is a long
  random string that is not in any scanner wordlist; it appears in the
  contract only for the control probe.

## Verification
All probes are plain HTTP requests from outside.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /api/status` | 200, version 2.11.1 | 200, version 2.11.1 |
| `GET /api/users/admin/check` | 404, JSON, "No administrator account found inside the database" | 204, empty body |
| `POST /api/users/admin/init`, valid name and password | not sent | 409, "An administrator user already exists", no user object |
| `POST /api/users/admin/init`, empty password | 400, "Invalid password" | not sent |
| `POST /api/auth` as `vsprobe` (the name the init request asked for) | not sent | 422, "Invalid credentials", no token |
| `POST /api/auth` as `admin` with the provisioned password (control) | 422, "Invalid credentials", no token | 200, a JWT |
| `GET /api/users/admin/check` again | 404, same message | not sent |

The primary proof on the vulnerable state is the read-only check. Portainer's
own setup page calls `GET /api/users/admin/check` to decide whether to show
the "create the first administrator" form, and the init handler takes the
same decision from the same query (administrators in the database: none means
create, any means 409). A 404 from the check is therefore the server saying
that the next valid init request will be accepted.

The vulnerable state is deliberately not claimed. A successful init is
permanent: the account cannot be removed again without another administrator,
so a probe that sent it would turn the target into an initialised instance
for every later scan. The init request that is sent carries an empty
password, which the handler rejects at validation before it looks at the
database; it shows that the route is reachable without credentials and
changes nothing, and the second check proves the window is still open
afterwards. The failed `admin` login shows that the 404 is not a cosmetic
answer: the account really does not exist.

The patched probes do send a complete, valid init request, because there it
is harmless: the refusal is positive (409 with Portainer's own message), the
`vsprobe` login that follows shows nothing was created, and the `admin`
control login shows the refusal comes from the provisioned administrator and
not from a broken service.

The takeover itself was reproduced once by hand on a throwaway upstream
container (2.1.1, same handler): the valid init request returned 200 with
the new administrator (`"Role":1`), the login returned a JWT, `GET /api/users` with
it listed the account and the check turned 204.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `portainer-init-deploy` (`GET /api/users/admin/check`) | fires 3/3 | silent 3/3 |
| `portainer-panel` (info) | fires | fires |

`portainer-init-deploy` asks the same read-only question as the primary
probe, which is the only non-destructive way to see this state; the contract
adds the login and init probes so the result does not rest on that one
answer. `portainer-panel` is a technology fingerprint and not a detector for
this finding.

## Building / running notes
The build only copies two files onto the upstream image, so it takes seconds
once the base is pulled. Portainer also listens on 8000 (the Edge tunnel
server) and 9443 (HTTPS with a self-signed certificate), which are not
declared or published.

On the vulnerable state a request that lands in the one-second restart every
five minutes (counted from container start) gets a connection error. The
verify probes run within seconds of start and are not affected; a long scan
may see one refused connection, which scanners retry.

To make a new hash for the patched state (bcrypt, as `--admin-password`
expects) and to refresh the pinned digests:

```bash
htpasswd -nbB admin '<password>' | cut -d: -f2
docker buildx imagetools inspect portainer/portainer-ce:2.11.1 | grep -m1 Digest
docker buildx imagetools inspect busybox:1.37.0-musl | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
