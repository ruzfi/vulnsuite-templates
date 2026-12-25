# opennms-horizon-default-login

> Config-axis target: the same official OpenNMS Horizon 36.0.6 image in both
> states, with PostgreSQL 16 as the only sidecar. The patched state changes
> the password of the built-in `admin` account once, through the users REST
> resource.

## Design
Not a version bug. The `users.xml` every Horizon installation starts with
holds the user `admin` with the password `admin` and `ROLE_ADMIN`. What the
pinned release does with that account was checked here before writing the
probes:

- Web interface: the login form on `/opennms/login.jsp` carries a CSRF token.
  Posting it with `admin` / `admin` answers 302 to
  `/opennms/account/selfService/passwordGate.jsp`, a page that asks for a new
  password and has a skip button. The session behind that redirect is
  already the administrator: `/opennms/admin/index.jsp` and the REST API
  answer 200 with it, whether the page is skipped or not.
- REST API: `/opennms/rest` and `/opennms/api/v2` take the pair as HTTP basic
  authentication on every route and never ask for a change.

So anyone who reaches the web port with the shipped pair is the monitoring
administrator.

- vulnerable: the image as it ships. The seed only waits until the REST API
  accepts `admin` / `admin`.
- patched: the same image and the same seed script, called with
  `change-password`. It sends `PUT /opennms/rest/users/admin` with
  `password=<new>&hashPassword=true` as `admin` / `admin`, which stores a new
  salted hash in `users.xml`. The user name, its role and every other setting
  are untouched.

The image has no setting or environment variable for the initial `admin`
password, which is why the change is a seed step and not configuration.

The second built-in account, `rtc` / `rtc`, is left as shipped in both
states. It only has `ROLE_RTC`, which the server uses internally to post
availability data to itself; the REST API answers it with 403. It is not
what this target is about.

## Verification
The HTTP probes are sent to port 8980 from outside the container.
`/opt/vulnsuite/vs-login.sh <password>` runs inside the container and signs
in to the web interface as `admin` the way a browser does (login page, CSRF
token, form post), because that needs the token and the cookie of the first
request. It prints where the login lands and what the session may read.

| request | vulnerable (shipped password) | patched (password changed) |
| --- | --- | --- |
| `GET /opennms/rest/info` without credentials (control) | 401, `Basic realm="OpenNMS Realm"` | the same |
| `GET /opennms/rest/info` as `admin` with a wrong password (control) | 401 | (not sent) |
| `GET /opennms/rest/info` as `admin` / `admin` | 200, version `36.0.6` | 401, no version |
| `GET /opennms/rest/whoami` as `admin` / `admin` | 200, `admin` with `ROLE_USER` and `ROLE_ADMIN` | 401 |
| `GET /opennms/rest/users` as `admin` / `admin` | 200, the user list with the stored password hashes | 401 |
| `vs-login.sh vs-wrong` (control) | the four refused lines below | (not sent) |
| `vs-login.sh admin` | lands on `passwordGate.jsp`, the four accepted lines below | the four refused lines below |
| `rest/info`, `rest/whoami`, `rest/users` with the patched password (control) | (password not set) | 200, the same bodies as the default pair on vulnerable |
| `vs-login.sh` with the patched password (control) | (password not set) | lands on `index.jsp`, otherwise the accepted lines |

An accepted form login on the vulnerable state:

```
login: 302 /opennms/account/selfService/passwordGate.jsp
whoami: {"internal":true,"roles":["ROLE_USER","ROLE_ADMIN"],"fullName":"Administrator","id":"admin"} [200]
admin page: 200
user list: "user-id":"admin" "user-id":"rtc" [200]
```

A refused one:

```
login: 302 /opennms/login.jsp?login_error=1
whoami: {"servlet":"cxfRestServlet","message":"Unauthorized","url":"/opennms/rest/whoami","status":"401"} [401]
admin page: 302
user list: [401]
```

The vulnerable probes show what the finding means: the well-known pair is
the administrator on the API and in the web interface. `rest/users` is a
resource only `ROLE_ADMIN` may read, and the form login shows that the
change-password page does not stand between the default pair and the
administration pages. Every probe is a read; no user, node or setting is
created or changed. The wrong-password controls show the server does check
the password.

The patched assertions are positive: the server's own 401 and the
`login_error=1` redirect for `admin` / `admin`, and in the same run the
changed password doing everything the default pair did on the vulnerable
state. Those controls show the server and its database are up and `admin`
exists and is still the administrator, so the refusal is the changed
password and not a dead backend or a missing account. With the changed
password the login goes straight to `index.jsp`: the change-password page is
only shown while the password is the default.

Horizon does not block an account after failed logins, so the refused
attempts leave nothing behind.

## Detection
`detection: custom-only`. The installed nuclei templates (v3.11.1, run
2026-12-25) have no default-login check for OpenNMS. The two templates for
the product's web interface were run three times against each state:

| template | vulnerable | patched |
| --- | --- | --- |
| `opennms-web-console` (info) | 3/3 | 3/3 |
| `opennms-dashboard-exposure` | 0/3 | 0/3 |

`opennms-web-console` is a fingerprint of the login page and fires on both
states, as expected. `opennms-dashboard-exposure` looks for the dashboard
navigation in a page served without a login, which is a different finding;
both states redirect such requests to `login.jsp`, so it is rightly silent.
A run of all templates tagged `default-login` against the vulnerable state
reported nothing either. A check for this target sends
`GET /opennms/rest/whoami` with basic authentication `admin` / `admin` and
looks for a 200 whose JSON body names `"id":"admin"` and `ROLE_ADMIN`; a
refused pair answers 401 with `WWW-Authenticate: Basic realm="OpenNMS Realm"`.
The form login needs the `_csrf` value and the `JSESSIONID` cookie of
`login.jsp` first; `admin` / `admin` then answers 302 to
`account/selfService/passwordGate.jsp`, a refused pair 302 to
`login.jsp?login_error=1`.

## Building / running notes
`opennms/horizon` and `postgres:16-alpine` are official and multi-arch
(linux/amd64 and linux/arm64), pinned by their index digests, so the target
runs natively on both. Only the two scripts are added to the image. The
container runs the image's own `-s` start (create or update the database
schema, then start) as its non-root user 10001 and needs no extra
capability. Only the Horizon core and PostgreSQL run: no Minion, Sentinel,
Kafka, Elasticsearch or Grafana.

The image is about 1.2 GB compressed, hence the `heavy` tag, and the JVM
keeps the image's default of a 1 GB heap; expect about 2 GB of memory for
the core and about a minute on a fast host until the web interface answers.

To refresh the digests, run `docker buildx imagetools inspect` on
`opennms/horizon:36.0.6` and `postgres:16-alpine`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
