# nacos-default-login

> Config-axis target: the same official `nacos/nacos-server` image in both
> states, authentication enabled in both. The patched state changes the
> password of the built-in `nacos` account in its seed step.

## Design
Not a version bug. In standalone mode with embedded storage, this release
line creates its user table from the schema it ships, and that schema inserts
one account, `nacos`, with the bcrypt hash of the password `nacos` and the
role `ROLE_ADMIN`. Turning authentication on does not touch that account and
nothing asks for a new password, so until somebody changes it the well-known
pair logs in as global administrator.

Both states run `v2.3.2-slim` with `MODE=standalone`,
`NACOS_AUTH_ENABLE=true` and their own values for `NACOS_AUTH_TOKEN`,
`NACOS_AUTH_IDENTITY_KEY` and `NACOS_AUTH_IDENTITY_VALUE`. The token signing
key is therefore not the old shipped default, and a token cannot be forged
offline with it: the only way in here is the password. (The signing key is
written in the contract and so is public; it stands in for a key an operator
chose, it does not make the target a hardened deployment.)

- vulnerable: the image as it starts, the `nacos` account untouched. The seed
  step only publishes one configuration entry,
  `vs-canary.properties` in `DEFAULT_GROUP`, holding
  `spring.datasource.password=vs-canary-5f1c9a7e2b`.
- patched: the same seed, followed by the documented password change,
  `PUT /nacos/v1/auth/users` with `username=nacos` and a long random
  `newPassword`, sent with a token from a `nacos` / `nacos` login. The
  account, its role and every other setting are untouched.

The password change takes effect at once for logins. Tokens are stateless
and stay valid until they expire (`tokenTtl`, five hours), so a token issued
before the change would still work; the only one that exists in the patched
state is the one the seed step used and discarded.

## Verification
The HTTP probes are sent to port 8848 from outside the container. Nacos
accepts `username` and `password` as request parameters on any protected
route and checks them the same way the login route does, so those probes need
no token from an earlier request. One `exec` probe in each state performs the
real two-step flow with `curl` inside the container: log in, take the
`accessToken` from the answer and use it.

| request | vulnerable (password untouched) | patched (password changed) |
| --- | --- | --- |
| `GET /nacos/v1/console/server/state` (control) | 200, `auth_enabled` true, standalone, the pinned version | the same |
| `GET /nacos/v1/cs/configs` for the canary entry, no credentials (control) | 403 `user not found!` | the same |
| same, as `nacos` with a wrong password (control) | 403 `user not found!` | (not sent) |
| `POST /nacos/v1/auth/login` as `nacos` / `nacos` | 200, an `accessToken`, `globalAdmin` true | 403 `user not found!`, no token |
| canary entry as `nacos` / `nacos` | 200, the canary value | 403 `user not found!` |
| `GET /nacos/v1/auth/users` as `nacos` / `nacos` | 200, one user, `nacos`, with its bcrypt hash | 403 `user not found!` |
| `GET /nacos/v1/auth/roles` as `nacos` / `nacos` | 200, `nacos` has `ROLE_ADMIN` | (not sent) |
| `exec`: login as `nacos` / `nacos`, then use the token | token issued; canary entry 403 without it and readable with it; user list readable | `refused: user not found!` |
| `POST /nacos/v1/auth/login` with the new password (control) | (password not set) | 200, an `accessToken`, `globalAdmin` true |
| canary entry with the new password (control) | (password not set) | 200, the canary value |
| `GET /nacos/v1/auth/roles` with the new password (control) | (password not set) | 200, `nacos` has `ROLE_ADMIN` |

The vulnerable probes show what the finding means: the well-known pair is
the global administrator, it reads a configuration entry that anonymous
requests cannot, and it lists the users and roles. The no-credentials and
wrong-password controls show that Nacos does check credentials, so the 200
is the default pair and not open access. The probes only read; they create
no user and change no configuration.

The patched assertions are positive: Nacos' own refusal for `nacos` /
`nacos` on the login route and on two protected reads, and in the same run
the new password logging in, reading the canary entry and showing that
`nacos` still exists and still holds `ROLE_ADMIN`. So the refusal is the
changed password and not a dead listener, a missing account or a lost
configuration store.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:nacos-default-login` fires on the vulnerable state (3/3,
  reporting `nacos` / `nacos` on `/nacos/v1/auth/users/login`) and stays
  silent on the patched one (0/3). It posts the pair to
  `/v1/auth/users/login` and then `/nacos/v1/auth/users/login` and wants a
  200 JSON answer with `"accessToken":` and `"username":`; the patched
  server answers 403 `user not found!`. After the three patched runs the new
  password still logged in, so the silence is not a lockout.

## Building / running notes
The base is the official `nacos/nacos-server:v2.3.2-slim` image pinned by
its index digest, published for `linux/amd64` and `linux/arm64`, so the
target runs natively on either. Nothing is built. The server needs roughly
20 to 40 seconds to answer `/nacos/v1/console/health/readiness`; the seed
step runs after that with the `curl` the image ships. On a heavily loaded
host the embedded Derby database can fail to open in time during boot and
the container exits; running the state again resolves it. The three `JVM_*`
variables only keep the heap modest. The console is at `/nacos/`.

To refresh the digest:

```bash
docker buildx imagetools inspect nacos/nacos-server:v2.3.2-slim
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
