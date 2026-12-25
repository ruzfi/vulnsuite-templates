# nacos-2.2.0-default-token-secret-auth-bypass

> Two states from the same upstream image family with authentication enabled
> in both; the vulnerable one signs its login tokens with the key the image
> ships, the patched one with a key the operator had to supply.

## Design
When authentication is on, Nacos answers a successful login with a JWT
(`accessToken`) signed with the HMAC key in
`nacos.core.auth.plugin.nacos.token.secret.key`, and later accepts any token
whose signature checks out against that key. The token carries only a user
name and an expiry, so whoever knows the key can write a token for the
`nacos` administrator without ever logging in. The affected releases ship a
fixed value for that key.

Both states run the official multi-arch `nacos/nacos-server` slim image in
standalone mode (embedded Derby, the built-in `nacos` account) with
`NACOS_AUTH_ENABLE=true`, which the image turns into
`-Dnacos.core.auth.enabled=true`. Authentication is therefore enforced in
both states, and the flaw is the key, not a missing login.

- **vulnerable**: `v2.2.0-slim` as shipped. Its `conf/application.properties`
  reads `nacos.core.auth.plugin.nacos.token.secret.key=${NACOS_AUTH_TOKEN:SecretKey0123...}`,
  and the contract does not set `NACOS_AUTH_TOKEN`, so the well-known default
  is in use.
- **patched**: `v2.2.1-slim`, whose `conf/application.properties` reads
  `...token.secret.key=${NACOS_AUTH_TOKEN}` with no fallback (the same goes
  for the server identity key and value). The contract supplies the three
  values the fixed image demands (`NACOS_AUTH_TOKEN`,
  `NACOS_AUTH_IDENTITY_KEY`, `NACOS_AUTH_IDENTITY_VALUE`).

Two things about the patched side are worth knowing:

- The upstream fix is the removal of the default from the distribution's
  configuration. The `v2.2.0.1-slim` Docker image is built from the fixed release but
  still has the old default in its own `conf/application.properties`
  (checked: a token signed with the default key is accepted there), so it
  cannot serve as the patched state. `v2.2.1-slim` is the first image in
  which the default is gone. The two states therefore differ by one minor
  release rather than by the fix alone.
- Started with authentication on and none of the three variables set,
  `v2.2.1-slim` refuses to boot (`Could not resolve placeholder
  'NACOS_AUTH_IDENTITY_KEY'`). That is the fix doing its job, but a target
  that does not start proves nothing, so the patched state gives it a key.
  The key is written in the contract and is therefore public: the patched
  state shows that the default key no longer works, it is not a hardened
  deployment. The built-in `nacos` / `nacos` password is likewise left alone
  in both states because it is a separate weakness.

The three `JVM_*` variables only keep the heap modest and are shared by both
states.

## Verification
All requests are anonymous. The two tokens in the contract were written for
this target: header `{"alg":"HS256"}`, payload
`{"sub":"nacos","exp":4102444800}`, one signed with the shipped default key
and one with an unrelated key. Nacos base64-decodes the configured value
before use, so the HMAC key is the decoded bytes of the default string (its
first 68 characters, the 69th is an incomplete group the decoder drops).

| request | vulnerable (2.2.0) | patched (2.2.1) |
| --- | --- | --- |
| `POST /nacos/v1/auth/login` with `nacos` / `nacos` | 200, `{"accessToken":"…"}` | 200, `{"accessToken":"…"}` |
| `GET /nacos/v1/auth/roles?pageNo=1&pageSize=9&search=accurate` | 403 `"message":"unknown user!"` | 403 `"message":"user not found!"` |
| same, `&accessToken=<signed with an unrelated key>` | 403 `"message":"token invalid!"` | 403 `"message":"Invalid signature"` |
| same, `&accessToken=<signed with the default key>` | 200, `"pageItems":[{"role":"ROLE_ADMIN","username":"nacos"}]` | 403 `"message":"Invalid signature"` |

The login control shows that the auth system is up and issues tokens on both
states, so the patched refusal is not a broken instance. The second and
third rows show that the role list is protected and that signatures are
really checked on both states: a token is not accepted merely for being
well-formed. The last row is the flaw: the only difference from the row
above is the signing key, and on the vulnerable state it yields the
administrator's role list. The probes only read; they create no user and
change no configuration. Every patched assertion is a positive match on the
server's own 403 body.

## Detection
`nuclei:nacos-authentication-bypass`
(`http/misconfiguration/nacos-authentication-bypass.yaml`, nuclei v3.11.1)
was run three times against each state on 2026-12-25:

| state | hits |
| --- | --- |
| vulnerable (2.2.0) | 0 / 3 |
| patched (2.2.1) | 0 / 3 |

`detection` is `custom-only` because the public template never gets its
token evaluated on this release. It requests
`/nacos/v1/auth/users?pageNo=1&pageSize=10&accessToken=<token>`, and the user
list handler of this release line only maps requests that carry
`search=accurate` or `search=blur`. Without it the server answers 500
(`Parameter conditions "search=accurate" OR "search=blur" not met`) in both
states, before any token check. The id is listed in `detected_by` for a
corrected copy that adds `&search=accurate` to both paths and keeps the
original token and matchers (`"username":` and `"password":` in a JSON
response with status 200): 3 / 3 on vulnerable, 0 / 3 on patched
(2026-12-25). The patched state answers that request with 403
`Invalid signature`.

## Building / running notes
Both images are published for `linux/amd64` and `linux/arm64`, so the target
runs natively on either. The server needs roughly 20 to 40 seconds to answer
`/nacos/v1/console/health/readiness`. On a heavily loaded host the embedded
Derby database can fail to open in time during boot (`Login timeout
exceeded` in the log) and the container exits; running the state again
resolves it. The console is at `/nacos/`.

To refresh the digests:

```bash
docker buildx imagetools inspect nacos/nacos-server:v2.2.0-slim
docker buildx imagetools inspect nacos/nacos-server:v2.2.1-slim
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
