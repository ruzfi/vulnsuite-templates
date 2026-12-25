# thingsboard-default-login

> Config-axis target: the same official `thingsboard/tb-postgres:3.6.4` image
> in both states. The patched state changes the password of every account the
> installer created, once, through `api/auth/changePassword`.

## Design
Not a version bug. The ThingsBoard installer creates the system administrator
`sysadmin@thingsboard.org` with the password `sysadmin`. The single-container
image runs the installer with `--loadDemo` on its first start, which adds a
demo tenant with the tenant administrator `tenant@thingsboard.org` / `tenant`
and four customer users (`customer`, `customerA`, `customerB`,
`customerC@thingsboard.org`) with the password `customer`. What the pinned
release does with those accounts was checked here before writing the probes:

- `POST /api/auth/login` with a shipped pair answers 200 with a JWT and a
  refresh token. Nothing in the answer, in the web interface or in the API
  asks for a new password, and the default security policy has no lockout
  and no forced reset.
- The JWT goes in the `X-Authorization: Bearer` header and is accepted on
  every route the account's authority allows. For `SYS_ADMIN` that is the
  tenant list, tenant creation and deletion, the tenant profiles and
  `/api/admin/*` (general, mail and security settings).

- vulnerable: the image as it ships. The seed only waits until the REST API
  answers a login attempt.
- patched: the same image and the same script, called with
  `change-passwords`. It logs in as each of the six installer accounts with
  the shipped password and posts the current and a long random new password
  to `api/auth/changePassword`, which is what the profile page of the web
  interface calls. Account names, authorities, the demo tenant and every
  setting are untouched.

The image has no setting or environment variable for the initial passwords,
which is why the change is a seed step and not configuration. The demo
accounts are changed too, so the patched state has no well-known pair left
on any authority level.

## Verification
The HTTP probes are sent to port 9090 from outside the container. The chained
checks (log in, then use the issued JWT) run inside the container as an
`exec` probe, `vs-thingsboard.sh probe`, which talks to `127.0.0.1:9090` with
the image's own `wget` and prints one line per check; the contract asserts
the whole output.

| check | vulnerable (image default) | patched (passwords changed) |
| --- | --- | --- |
| `GET /api/tenants` without a token (control) | 401 `Authentication failed` | the same |
| login as `sysadmin@thingsboard.org` with a wrong password (control) | 401 `Invalid username or password` | 401 |
| login as `sysadmin@thingsboard.org` / `sysadmin` | 200, `token` and `refreshToken` | 401 `Invalid username or password`, no token |
| `GET /api/auth/user`, `GET /api/system/info` with that token | `SYS_ADMIN`, version `3.6.4` | (no token) |
| `GET /api/tenants`, `/api/admin/settings/general`, `/api/admin/securitySettings` with that token | 200, 200, 200, the tenant list is `Tenant` | (no token) |
| `POST /api/tenant` title `vs-probe`, list, `DELETE /api/tenant/<id>`, list | 200, listed, 200, gone | (not sent) |
| login as `tenant@thingsboard.org` / `tenant` | 200, `TENANT_ADMIN`, `GET /api/tenants` 403 | 401 |
| login as `customer@thingsboard.org` / `customer` | 200, `CUSTOMER_USER`, `GET /api/tenants` 403 | 401 |
| login as `sysadmin@thingsboard.org` with the patched password (control) | (password not set) | 200, `SYS_ADMIN`, version `3.6.4`, the three reads 200 |
| login as the tenant and the customer with their patched passwords (control) | (password not set) | 200, `TENANT_ADMIN` and `CUSTOMER_USER`, `GET /api/tenants` 403 |

The vulnerable probes show what the finding means: the well-known pair is
the system administrator. The tenant list and `/api/admin/*` are routes only
`SYS_ADMIN` may call; the tenant and customer logins get 403 on the tenant
list in the same run, which shows the route is restricted and the 200 is the
authority of the default system administrator. The account is also accepted
for a write: one empty tenant named `vs-probe`, deleted again in the same
run, and the last list shows only the demo tenant is left. No user, device,
setting or existing tenant is touched. The no-token and wrong-password
controls show the server does check credentials.

The patched assertions are positive: ThingsBoard's own 401 for each shipped
pair, and in the same run the changed passwords logging in with the same
authorities and reading the same routes. Those controls show the server is
up and the accounts still exist with their roles, so the refusal is the
changed password and not a dead listener or a missing account.

The default security settings have no maximum of failed login attempts, so
the failed attempts in the probes and in a scanner run do not lock an
account.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:thingsboard-default-login` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It posts `sysadmin@thingsboard.org`
  / `sysadmin` to `/api/auth/login`, wants a 200 with `token` and
  `refreshToken`, then calls `/api/auth/user` with the token and wants
  `SYS_ADMIN` and the account's email. The patched server answers the login
  with 401, so the second request is never sent. After the three patched
  runs the changed password still logged in. The template was added to
  projectdiscovery/nuclei-templates on 2026-12-09
  (`http/default-logins/thingsboard/thingsboard-default-login.yaml`); a
  templates release older than that does not have it, and it was run here
  from a current checkout of the repository, unmodified.
- `nuclei:thingsboard-panel` (the login panel, informational) reports both
  states and says nothing about the password, so it is not listed in
  `detected_by`.

The template only tries the system administrator. The tenant and customer
demo pairs are covered by the verify probes alone.

## Building / running notes
The base is the official multi-arch `thingsboard/tb-postgres:3.6.4` image
pinned by its index digest, so the target runs natively on amd64 and arm64.
Only the script is added. The image is one container with ThingsBoard and
its own PostgreSQL 12, running as the image's non-root `thingsboard` user;
it needs no extra capability and runs with `no-new-privileges`.

The first start initialises PostgreSQL, runs the installer with the demo
data and then starts the server, which took about a minute and a half here
on arm64; the healthcheck allows ten minutes for slower hosts and emulation.
Every `vulnsuite run` is a first start, since the `/data` volume is not
kept. `JAVA_OPTS` is set to `-Xms256m -Xmx768m`; the image appends its own
garbage collector options to it.

To refresh the digest:

```bash
docker buildx imagetools inspect thingsboard/tb-postgres:3.6.4
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
