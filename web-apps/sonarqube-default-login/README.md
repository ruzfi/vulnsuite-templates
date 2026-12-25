# sonarqube-default-login

> Config-axis target: the same official `sonarqube:9.9.8-community` image in
> both states. The patched state changes the password of the built-in
> administrator once, through `api/users/change_password`.

## Design
Not a version bug. A fresh SonarQube database contains one user, `admin`,
member of `sonar-administrators`, with the password `admin`. What the pinned
release does with that account was checked here before writing the probes:

- Browser: `POST /api/authentication/login` with `admin` / `admin` answers
  200 and sets a `JWT-SESSION` cookie. With that cookie every page request
  (`/projects`, `/admin/users`) is answered with a 302 to
  `/account/reset_password`, so the web interface cannot be used until the
  password is changed.
- Web API: nothing of that applies. The same cookie, and plain HTTP basic
  authentication with `admin` / `admin`, are accepted on every `/api` route,
  reads and writes, and no route asks for a new password.

So the forced change protects the person at the browser and nobody else: a
client that talks to the API is the administrator with the shipped pair.

- vulnerable: the image as it ships. The seed only waits until
  `api/system/status` reports `UP`.
- patched: the same image and the same seed script, called with
  `change-password`. It then posts `login=admin`, `previousPassword=admin`
  and a long random password to `api/users/change_password`, which is the
  documented way to change it and what the reset page itself calls. The user
  name, the groups and every setting are untouched.

The image has no setting or environment variable for the initial
administrator password, which is why the change is a seed step and not
configuration.

## Verification
All probes are HTTP requests to port 9000 from outside the container. Basic
authentication carries the credentials, so no probe depends on a cookie from
an earlier one.

| request | vulnerable (image default) | patched (password changed) |
| --- | --- | --- |
| `GET /api/system/status` (control) | 200, the pinned version, `UP` | the same |
| `GET /api/system/info` without credentials (control) | 401 | the same |
| `GET /api/system/info` as `admin` with a wrong password (control) | 401 | (not sent) |
| `GET /api/authentication/validate` as `admin` with a wrong password (control) | 200 `{"valid":false}` | (not sent) |
| `GET /api/authentication/validate` as `admin` / `admin` | 200 `{"valid":true}` | 200 `{"valid":false}` |
| `POST /api/authentication/login` as `admin` / `admin` | 200 with a `JWT-SESSION` cookie | 401, no cookie |
| `GET /api/system/info` as `admin` / `admin` | 200, the system information | 401 |
| `GET /api/users/search` as `admin` / `admin` | 200, `admin` in `sonar-administrators` | 401 |
| `POST /api/user_tokens/generate` name `vs-probe` as `admin` / `admin` | 200, a `squ_` token | 401 |
| `GET /api/user_tokens/search`, `POST /api/user_tokens/revoke`, `GET /api/user_tokens/search` as `admin` / `admin` | 200 token listed, 204, 200 empty list | (not sent) |
| `GET /api/system/info` with the patched password (control) | (password not set) | 200, the system information |
| `GET /api/authentication/validate` with the patched password (control) | (password not set) | 200 `{"valid":true}` |
| `POST /api/authentication/login` with the patched password (control) | (password not set) | 200 with a `JWT-SESSION` cookie |
| `GET /api/users/search` with the patched password (control) | (password not set) | 200, `admin` in `sonar-administrators` |
| `GET /api/user_tokens/search` with the patched password (control) | (password not set) | 200, empty list |

`api/authentication/validate` always answers 200 and reports the result in
the body, so it is asserted on `valid`, not on the status. The refusal with a
status is shown on the other routes, where SonarQube answers 401 with an
empty body.

The vulnerable probes show what the finding means: the well-known pair is
the instance administrator. `api/system/info` is a route only a system
administrator may read, the user list shows the account in
`sonar-administrators` (the groups are only returned to an administrator),
and the account is accepted for a write. The write is one user token named
`vs-probe` for the `admin` account itself, revoked again in the same run; the
last probe shows the token list is empty afterwards. No user, project,
setting or plugin is touched. The no-credentials and wrong-password controls
show the server does check credentials, so the 200 is the default pair and
not anonymous access (this release forces authentication by default).

The patched assertions are positive: SonarQube's own refusal for `admin` /
`admin` on the validation route, on the login route, on two reads and on a
write, and in the same run the changed password reading the system
information, logging in and listing the users. Those controls show the
server is up and the `admin` account exists and is still the administrator,
so the refusal is the changed password and not a dead listener or a missing
account. The empty token list shows the refused write created nothing.

SonarQube has no login lockout, so the failed attempts in the probes and in
a scanner run do not change the result of later ones.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:sonarqube-default-login` fires on the vulnerable state (3/3,
  reporting `admin` / `admin`) and stays silent on the patched one (0/3). It
  posts the four combinations of `sonar` and `admin` to
  `/api/authentication/login` and wants a 200 with an empty body and a
  `JWT-SESSION` cookie; the patched server answers 401 to all four. After
  the three patched runs the changed password still read
  `api/system/info`.
- `nuclei:sonarqube-login` (the login panel, informational) reports both
  states and says nothing about the password, so it is not listed in
  `detected_by`.

## Building / running notes
The base is the official multi-arch `sonarqube:9.9.8-community` image pinned
by its index digest, so the target runs natively on amd64 and arm64. Only the
seed script is added. SonarQube runs standalone with its embedded H2
database (evaluation mode) and its embedded Elasticsearch, in one container,
as the image's own non-root user. Startup takes about half a minute on a
fast host; the HTTP port answers earlier than that with `STARTING`, which is
why both states wait in the seed for `UP`.

Elasticsearch and `vm.max_map_count`: with the embedded H2 database
SonarQube starts Elasticsearch bound to loopback and without enforced
bootstrap checks (the generated `elasticsearch.yml` and the process
arguments were inspected), so a low host value is not fatal as it is with an
external database. The host used here has `vm.max_map_count` 262144; a host
with a lower value was not available to confirm it. The target needs no
extra capability and runs with `no-new-privileges`.

To refresh the digest:

```bash
docker buildx imagetools inspect sonarqube:9.9.8-community
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
