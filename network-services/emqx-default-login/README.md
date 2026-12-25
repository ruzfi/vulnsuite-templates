# emqx-default-login

> Config-axis target: the same official `emqx/emqx` image in both states. The
> patched state sets one environment variable,
> `EMQX_DASHBOARD__DEFAULT_PASSWORD`.

## Design
Not a version bug. On first start EMQX creates one dashboard administrator
from two settings, `dashboard.default_username` and
`dashboard.default_password`, whose shipped values are `admin` and `public`.
The dashboard asks for a new password when somebody logs in through the
browser with that pair, but nothing enforces it: until then the account works
as it is, both in the web interface and on `POST /api/v5/login`, which
returns a bearer token for the whole REST API on the same port.

- vulnerable: the image as it ships, no configuration added. The vulnerable
  state is the image default.
- patched: the same image started with
  `EMQX_DASHBOARD__DEFAULT_PASSWORD` set to a long random value, which is the
  environment form of `dashboard.default_password`. EMQX reads it when it
  creates the administrator on first start, so the account never exists with
  the password `public`. The user name, the listeners and every other
  setting are untouched.

The setting only takes effect on a node with no dashboard user yet. On a node
that already has one, the supported way is `emqx ctl admins passwd` or the
dashboard's own password form. Both states here start from an empty data
directory, so the setting applies.

## Verification
HTTP probes go to the dashboard listener on 18083 from outside the container.
`files/common/vs-emqx-probe` is a shell script run inside the container with
the image's own `curl`; it is needed because the impact is a second request
that carries the token returned by the first.

| request | vulnerable (image default) | patched (`dashboard.default_password` set) |
| --- | --- | --- |
| `GET /api/v5/users` without credentials (control) | 401 `AUTHORIZATION_HEADER_ERROR`, `WWW-Authenticate: Basic Realm="emqx-dashboard"` | the same |
| `POST /api/v5/login` as `admin` with a wrong password (control) | 401 `BAD_USERNAME_OR_PWD` | (not sent) |
| `POST /api/v5/login` as `admin` / `public` | 200 with a token | 401 `BAD_USERNAME_OR_PWD`, no token |
| `POST /api/v5/login` as `admin` with the patched password (control) | (not sent) | 200 with a token |
| probe: `GET` and `POST /api/v5/users` without a token | 401 and 401 | the same |
| probe: login as `admin` / `public` | 200, version and edition | 401 `BAD_USERNAME_OR_PWD` |
| probe: `GET /api/v5/users` with that token | 200, one user, `admin` | (no token) |
| probe: `POST /api/v5/users` creating `vs_probe`, list, `DELETE`, list | 200, listed, 204, gone | (no token) |
| probe: `POST /api/v5/logout`, then the token again | 204, 401 | (no token) |
| probe: login with the patched password, list users, log out (control) | (password not set) | 200, one user, `admin`, 204, 401 |

The vulnerable probes show what the finding means: the well-known pair is the
broker's administrator. The API returns a token, the token reads the list of
dashboard users, and it is accepted for a write. The write is one extra
dashboard user with a random password that is deleted again in the same run;
no client, topic, message, rule, listener or authentication setting is
touched, and the token is revoked at the end. The wrong-password and no-token
controls show the dashboard does check credentials, so the 200 is the default
pair and not an open API.

The patched assertions are positive: EMQX's own refusal for `admin` /
`public`, and in the same run a successful login with the configured password
whose token reads the user list. That control shows the dashboard is up, the
`admin` account exists and the API works, so the refusal is the changed
password and not a dead listener or a missing account. The user list holding
only `admin` shows nothing was created.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:emqx-default-login` fires on the vulnerable state (3/3, on
  `/api/v5/login`) and stays silent on the patched one (0/3). It posts
  `admin` / `public` to `/api/v4/auth` and `/api/v5/login` and, for the v5
  path, wants a JSON 200 holding `"token":` and `"license":`; the patched
  broker answers 401. The v4 path does not exist in this release (404).
- `nuclei:emqx-panel` (info) fires on both states (3/3 each) and is not
  listed in `detected_by`: the login page is there either way, so it only
  says an EMQX dashboard is reachable.
- `nuclei:emqx-detect` (info) is silent on both states (0/3 each). It hashes
  `/static/emq.ico`, a path of the 4.x dashboard that this release does not
  serve.

## Building / running notes
The base is the official multi-arch `emqx/emqx:5.8.9` image pinned by its
index digest, so the target runs natively on amd64 and arm64. Nothing is
built beyond the overlay layer. Only the dashboard port is declared; the MQTT
listeners (1883, 8883, 8083, 8084) run inside the container but are not part
of this finding. The node takes several seconds to boot before the dashboard
listener answers. To refresh the digest:

```bash
docker buildx imagetools inspect emqx/emqx:5.8.9
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
