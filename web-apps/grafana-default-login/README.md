# grafana-default-login

> Config-axis target: the same official `grafana/grafana` image in both
> states. The patched state sets one environment variable,
> `GF_SECURITY_ADMIN_PASSWORD`.

## Design
Not a version bug. On first start, with an empty data directory, Grafana
creates one server administrator from two settings in the `[security]`
section, `admin_user` and `admin_password`, whose shipped values are `admin`
and `admin`. The browser login offers a change-password form after the first
login with that pair, but the form has a skip link and the HTTP API never
asks: until somebody changes it the account works as it is, on `POST /login`
and with HTTP basic authentication on every `/api` route.

- vulnerable: the image as it ships, no configuration added. The vulnerable
  state is the image default.
- patched: the same image started with `GF_SECURITY_ADMIN_PASSWORD` set to a
  long random value, which is the environment form of
  `[security] admin_password`. Grafana reads it when it creates the
  administrator, so the account never exists with the password `admin`. The
  user name and every other setting are untouched.

The setting only takes effect while the database has no administrator yet. On
an instance that already has one, the supported ways are the profile page or
`grafana cli admin reset-admin-password`. Both states here start from an
empty data directory, so the setting applies.

## Verification
All probes are HTTP requests to port 3000 from outside the container. Basic
authentication carries the credentials, so no probe depends on a session
cookie from an earlier one.

| request | vulnerable (image default) | patched (`admin_password` set) |
| --- | --- | --- |
| `GET /api/health` (control) | 200, the pinned version | the same |
| `GET /api/admin/settings` without credentials (control) | 401 `auth.unauthorized` | the same |
| `GET /api/admin/settings` as `admin` with a wrong password (control) | 401 `password-auth.failed` | (not sent) |
| `POST /login` as `admin` / `admin` | 200 with a `grafana_session` cookie | 401 `password-auth.failed`, no cookie |
| `GET /api/user` as `admin` / `admin` | 200, user 1, `isGrafanaAdmin` true | (not sent) |
| `GET /api/admin/settings` as `admin` / `admin` | 200, the server settings | 401 `password-auth.failed` |
| `GET /api/org/users` as `admin` / `admin` | 200, one user, `admin` with role `Admin` | (not sent) |
| `POST /api/folders` creating `vs-probe` as `admin` / `admin` | 200, created by `admin` | 401 `password-auth.failed` |
| `GET`, `DELETE`, `GET /api/folders/vs-probe` as `admin` / `admin` | 200, 200 `Folder deleted`, 404 | (not sent) |
| `GET /api/admin/settings` with the patched password (control) | (password not set) | 200, the server settings |
| `POST /login` with the patched password (control) | (password not set) | 200 with a `grafana_session` cookie |
| `GET /api/user` with the patched password (control) | (password not set) | 200, user 1, `isGrafanaAdmin` true |
| `GET /api/folders/vs-probe` with the patched password (control) | (password not set) | 404 |

The vulnerable probes show what the finding means: the well-known pair is the
Grafana server administrator. `/api/admin/settings` is a route only a server
administrator may read, the user record says `isGrafanaAdmin`, and the
account is accepted for a write. The write is one empty folder with a fixed
uid that is deleted again in the same run; no user, data source, dashboard,
plugin or setting is touched. The no-credentials and wrong-password controls
show Grafana does check credentials, so the 200 is the default pair and not
anonymous access.

The patched assertions are positive: Grafana's own refusal for `admin` /
`admin` on the login API, on a read and on a write, and in the same run the
configured password reading the server settings, logging in and reading the
administrator's own record. Those controls show the server is up, the `admin`
account exists and is the server administrator, so the refusal is the changed
password and not a dead listener or a missing account. The 404 for the probe
folder shows the refused write created nothing.

Grafana locks a login name after five failed attempts inside five minutes
(`brute_force_login_protection_max_attempts`), and a locked name is refused
with the same 401 `password-auth.failed` even when the password is right. The
probes stay under that limit on purpose: one failed attempt on the vulnerable
state and three on the patched one. The two controls that run after the
refusals on the patched state (`POST /login` and `GET /api/user` with the
configured password) also show the account is not locked at that point.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:grafana-default-login` fires on the vulnerable state (3/3,
  reporting `admin` / `admin`) and stays silent on the patched one (0/3). It
  posts two pairs to `/login`, `admin` / `prom-operator` and then `admin` /
  `admin`, and wants a 200 with a `grafana_session` cookie and `Logged in`
  in the body; the patched server answers 401 to both.

Every run of that template sends at least one wrong password for `admin`
(one on the vulnerable state, two on the patched one), so the login lockout
described above decides how often it can be repeated:

- vulnerable: the three runs were sent back to back right after the verify
  probes and all fired. Kept going without a pause, the fourth run still
  fired and the fifth was silent: by then `admin` had five failed attempts
  inside five minutes and Grafana refused `admin` / `admin` as well. So a
  vulnerable instance can look clean to a scanner that is repeated, or that
  shares the five-minute window with other password guesses.
- patched: the three runs were spaced so the account was never locked (two
  runs together, the third five minutes later, the first one five minutes
  after the verify probes), and after each run a request with the configured
  password still answered 200. The silence is therefore the changed
  password, not the lockout. Three more runs sent back to back were silent
  too, and after the third of those the configured password was refused
  until the window passed.

## Building / running notes
The base is the official multi-arch `grafana/grafana:13.4.1` (OSS) image
pinned by its index digest, so the target runs natively on amd64 and arm64.
Nothing is built. On first start Grafana's background installer downloads its
preinstalled app plugins from grafana.com. The target works without that
network access; the probes do not depend on those plugins.

Because of the login lockout described above, anything that sends more than
four wrong passwords for `admin` inside five minutes makes the account refuse
every password for the rest of that window, on both states. Wait five minutes
or start the state again before judging a scanner result.

To refresh the digest:

```bash
docker buildx imagetools inspect grafana/grafana:13.4.1
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
