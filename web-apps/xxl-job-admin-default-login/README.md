# xxl-job-admin-default-login

> Config-axis target: one XXL-JOB admin image and one MySQL database in both
> states, built from the upstream release source and seeded from the
> release's own SQL. The administrator's password is either the one the SQL
> creates or one set afterwards through the console.

## Design
Not a version bug and not a CVE. An XXL-JOB deployment has two parts: the
admin (scheduling center, a web console under `/xxl-job-admin` on port 8080)
and the executors that run the jobs. The admin keeps its users in the table
`xxl_job_user`, and the project's install script `doc/db/tables_xxl_job.sql`
inserts one row into it: `admin`, role administrator, with the MD5 of
`123456` as password. The console never asks for a change, so a deployment
that followed the quick start and stopped there accepts `admin` / `123456`
from anyone who reaches the port.

The account controls the whole scheduler: users, executor groups, jobs and
their logs. Jobs can be of a "GLUE" type whose source (shell, Groovy, Python,
PHP, Node.js, PowerShell) is edited in the console and sent to the executors
to run, so the login is also command execution on every executor registered
with this admin.

Two build contexts, used by both states:

- `src/Dockerfile`, build stage: the multi-arch `maven:3.9.9-eclipse-temurin-8`
  image pinned by digest downloads the release source archive named in
  `xxl-job-release`, checks its SHA-256 and the commit id recorded in the
  archive, and builds `xxl-job-admin` (with `xxl-job-core`) with
  `mvn --strict-checksums`. Nothing in the source is changed.
- `src/Dockerfile`, runtime stage: the multi-arch `eclipse-temurin:8u442-b06-jre`
  image pinned by digest (upstream's own Dockerfile uses `openjdk:8-jre-slim`,
  an image line that is deprecated) and the jar. The start command is
  upstream's, `java $JAVA_OPTS -jar /app.jar $PARAMS`, after a wait for the
  database port. The admin runs as the unprivileged user `xxl`; upstream's
  image runs it as root. The published `xuxueli/xxl-job-admin` images are
  amd64 only, which is why the image is built here.
- `sidecars/db/Dockerfile`: the official multi-arch `mysql:8.0` image pinned
  by digest, plus `tables_xxl_job.sql` taken unchanged from the same verified
  archive and placed in `/docker-entrypoint-initdb.d`, so MySQL runs it once
  on first start. The script creates the schema `xxl_job`, the sample
  executor group, one sample job and the `admin` user.

The admin reaches the database through upstream's `PARAMS` variable
(`--spring.datasource.url`, `username`, `password`), the way the project's
Docker instructions do it.

| state | what differs | effect |
| --- | --- | --- |
| vulnerable | nothing; the database is as the install script left it | `admin` / `123456` logs in |
| patched | after start, a `seed` step logs in once as `admin` / `123456` and calls the console's change-password function (`POST /user/updatePwd`) with a long random password | the stored hash changes; `admin` / `123456` is refused and so is a session cookie issued for it |

Why the patched state is a password change and not a newer release: the
vendor never changed this. Every later release, the 3.x line included, still
creates `admin` with `123456` in its install script. Changing the password in
the console (the "change password" entry in the user menu, which sends the
same request as the seed step) is the documented remedy and the minimal
toggle. Because the change happens after start, the patched state accepts the
default pair for the moment between the admin becoming healthy and the seed
step; the verify probes run after it.

What the patched state does not cover: this release stores the password as an
unsalted MD5, and the session cookie `XXL_JOB_LOGIN_IDENTITY` is not a random
token but the hex encoding of the user record, hash included. Whoever knows
the password hash can build the cookie. A strong password is therefore the
whole protection, and the console should not be reachable from untrusted
networks in any case. The admin's `xxl.job.accessToken` (the secret shared
with executors) is left empty as shipped in both states; it guards the
executor-facing `/api` endpoints, not the console login.

Only the admin and its database run. No executor is part of the target, so
the sample executor group has no registered address and no job can run
anywhere. The executor side is covered by
`xxl-job-executor-unauthenticated-access`.

## Verification
All probes are HTTP requests to port 8080 from outside the container. The
session cookie of this release is a pure function of the user record (see
above), so the probes send the cookie that belongs to a password as a fixed
header and do not depend on a cookie from an earlier probe. The login probe
asserts that the console issues exactly that cookie.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /toLogin` (control) | 200, the login page of the pinned version | the same |
| `POST /user/pageList` without a cookie (control) | 302 to `/toLogin` | the same |
| `POST /login` as `admin` with a wrong password (control) | `{"code":500,...}`, no cookie | (not sent) |
| `POST /login` as `admin` / `123456` | `{"code":200,...}` and the `XXL_JOB_LOGIN_IDENTITY` cookie | `{"code":500,...}`, no cookie |
| `POST /user/pageList` with the cookie for `123456` | 200, one user: `admin`, role 1, the MD5 of `123456` | 302 to `/toLogin` |
| `POST /jobgroup/pageList` with the cookie for `123456` | 200, the sample executor group | 302 to `/toLogin` |
| `POST /jobinfo/pageList` with the cookie for `123456` | 200, the sample job | 302 to `/toLogin` |
| `POST /login` with the patched password (control) | (password not set) | `{"code":200,...}` and the cookie for that password |
| the three lists with the cookie for the patched password (control) | (password not set) | 200, the same content, the user list showing the new hash |

All paths are under `/xxl-job-admin`. The login API answers HTTP 200 for both
outcomes and carries the result in the JSON `code`, so those probes assert on
the body and on the cookie.

The vulnerable probes show what the finding means: the well-known pair is the
scheduler's administrator. `/user/pageList` is a route the console serves to
administrators only, and it returns the user table with the password hashes;
the group and job lists are the objects an attacker would edit to run
commands on executors. Every request is a read. No user, group or job is
created or changed and nothing is triggered. The no-cookie and wrong-password
controls show the console does check credentials.

The patched assertions are positive: the console's own refusal for
`admin` / `123456` on the login API and the redirect to the login page for
the old session cookie on three routes, and in the same run the configured
password logging in and reading the same three lists. Those controls show the
admin and its database are up and the `admin` account exists and is still
the administrator, so the refusal is the changed password and not a dead
listener or a missing account. The user list in the control also shows the
stored hash is no longer the MD5 of `123456`.

This release has no login lockout, so the probes and scanner runs can be
repeated freely.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:xxljob-default-login` | 3/3 | 0/3 |

`xxljob-default-login` posts `userName=admin&password=123456` to
`/xxl-job-admin/login` (and to `/login`) and wants a 200 with `"code":200`,
`"msg"` and `"content"` in a JSON body plus the `XXL_JOB_LOGIN_IDENTITY`
cookie. The patched console answers `"code":500` without a cookie. The
informational `nuclei:xxljob-panel` reports the console (with version
`2.2.0`) on both states, as it should: the panel is there either way.

The template fits the 2.x login API. The 3.x line moved the login to another
route and response, so the same default account on a 3.x admin is not found
by it.

## Building / running notes
The first build downloads the source archive from GitHub and the Maven
dependencies from Maven Central (a few minutes); the admin image is about
430 MB uncompressed and the database image is the size of `mysql:8.0`. On
first start MySQL initialises its data directory and runs the install script
before it opens port 3306, and the admin waits for that port, so a start
takes around half a minute. The JVM heap is capped at 384 MB through
`JAVA_OPTS`.

To move to another release, update the three values in `src/xxl-job-release`
and `sidecars/db/xxl-job-release` (the commit id is the one the tag points
to; tags from 2.3.0 on have no `v` prefix, so the download URL needs the same
edit) and check the login: later 2.x releases ask for the old password in
`/user/updatePwd`, and 3.x changes the login route, the password hash and the
session cookie, which the fixed cookies in the probes depend on.

To refresh the database digest:

```bash
docker buildx imagetools inspect mysql:8.0
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
