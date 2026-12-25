# apollo-portal-default-login

> Config-axis target: one Apollo portal image and one MySQL database in both
> states, the database seeded from the release's own SQL. The portal user's
> password is either the one the SQL creates or one set afterwards through
> the portal.

## Design
Not a version bug and not a CVE. An Apollo deployment has three services:
the config service and the admin service of each environment, and one
portal, the web console (port 8070) through which people manage every
environment. The portal keeps its users in the table `Users` of its own
database, `ApolloPortalDB`, and the project's install script
`apolloportaldb.sql` inserts one row into it: `apollo`, with the bcrypt hash
of `admin` as password. The same script sets the portal setting `superAdmin`
to `apollo`. The portal never asks for a change, so a deployment that
followed the quick start and stopped there accepts `apollo` / `admin` from
anyone who reaches the port, on the sign-in form and as HTTP Basic
authentication on every route.

The account is the portal's super administrator: it manages users, the
portal's own settings and open API tokens, and it can read and publish the
configuration of every application in every environment the portal is
connected to. Application configuration is where database passwords and API
keys usually live.

What runs, in both states:

- the official multi-arch `apolloconfig/apollo-portal:2.4.0` image pinned by
  digest, unchanged. The start command waits for the database port and then
  runs the image's own `startup.sh`; the data source is given through the
  image's documented `SPRING_DATASOURCE_*` variables.
- `sidecars/db/Dockerfile`: the official multi-arch `mysql:8.0` image pinned
  by digest, plus `scripts/sql/profiles/mysql-default/apolloportaldb.sql`
  downloaded at the commit of the release tag (named in `apollo-release`,
  checked against a SHA-256) and placed unchanged in
  `/docker-entrypoint-initdb.d`, so MySQL runs it once on first start.

| state | what differs | effect |
| --- | --- | --- |
| vulnerable | nothing; the database is as the install script left it | `apollo` / `admin` signs in |
| patched | after start, a `seed` step calls the portal's user management function (`POST /users`) once as `apollo` / `admin` and sets a long random password for `apollo` | the stored hash changes; `apollo` / `admin` is refused on the form and as HTTP Basic |

Why the patched state is a password change and not a newer release: the
vendor never changed this. Later releases still create `apollo` with `admin`
in the install script. Changing the password in the portal (Admin Tools,
User Management, which sends the same request as the seed step) is the
documented remedy and the minimal toggle. Because the change happens after
start, the patched state accepts the default pair for the moment between the
portal becoming healthy and the seed step; the verify probes run after it.

Only the portal and its database run, to keep the target light. There is no
config service, admin service or `ApolloConfigDB`, so the one configured
environment (`DEV`) points at the placeholder meta server address the image
ships with, the portal reports it as unreachable, and there are no
applications or configuration items to read. The login, the user management
and the portal settings do not depend on those services. A scanner template
for the config or admin service has nothing to talk to here.

## Verification
All probes are HTTP requests to port 8070 from outside the container. The
portal accepts HTTP Basic authentication next to its session cookie, so the
read probes send the credentials in an `Authorization` header and do not
depend on a cookie from an earlier probe.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /signin` (control) | 200, the sign-in page | the same |
| `GET /user` without credentials (control) | 302 to `/signin` | the same |
| `POST /signin` and `GET /user` as `apollo` with a wrong password (control) | 302 to `/signin?#/error`, 302 to `/signin` | (not sent) |
| `POST /signin` as `apollo` / `admin` | 302 to `/` | 302 to `/signin?#/error` |
| `GET /user` as `apollo` / `admin` | 200, the user record of `apollo` | 302 to `/signin` |
| `GET /permissions/root` as `apollo` / `admin` | 200, `{"hasPermission":true}` | 302 to `/signin` |
| `GET /users` as `apollo` / `admin` | 200, the user list | 302 to `/signin` |
| `GET /server/portal-db/config/find-all-config` as `apollo` / `admin` | 200, the portal settings | 302 to `/signin` |
| `GET /system-info` as `apollo` / `admin` | 200, the pinned version | 302 to `/signin` |
| `POST /signin` with the patched password (control) | (password not set) | 302 to `/` |
| the five reads with the patched password (control) | (password not set) | 200, the same content |

The sign-in form answers 302 for both outcomes and carries the result in the
`Location` header, so those probes assert on it.

The vulnerable probes show what the finding means: the well-known pair is
the portal's super administrator. `/permissions/root` is the portal's own
answer to "is this user a super administrator", and the portal settings and
`/system-info` are routes it serves to super administrators only; the
settings include `consumer.token.salt`, the salt of the open API tokens.
Every request is a read. No user, application or setting is created or
changed. The no-credentials and wrong-password controls show the portal does
check credentials.

The patched assertions are positive: the portal's own refusal for
`apollo` / `admin` on the form and the redirect to the sign-in page on five
routes, and in the same run the configured password signing in and reading
the same five routes. Those controls show the portal and its database are
up and `apollo` exists and is still the super administrator, so the refusal
is the changed password and not a dead listener or a missing account.

The portal has no login lockout, so the probes and scanner runs can be
repeated freely.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25):

| template | vulnerable | patched |
| --- | --- | --- |
| `apollo-default-login` (`http/default-logins/apollo/apollo-default-login.yaml`) | 0/3 | 0/3 |

The template posts `apollo` / `admin` to `/signin`, then requests `/user`
and wants a 302 followed by a 200 with a JSON body that carries `"userId":`
or `"email":`. That is the right check for this portal, but the template
takes the pair from a pitchfork payload, and with it nuclei v3.11.1 sent
`GET /user` first and without the session cookie, then `POST /signin`. The
first answer is the redirect to the sign-in page, so the template is silent
in both states. A run of the whole `http/default-logins` directory and of
the `apollo` tag against the vulnerable state reported nothing either.

A local copy of the template with the pair written into the sign-in request
and no payload sends the two requests in order with the cookie. It fired
3/3 on the vulnerable state and 0/3 on the patched one, where the new
password still signed in afterwards.

## Building / running notes
The portal image is about 155 MB compressed and the database image is the
size of `mysql:8.0`. The first build of the database image downloads one SQL
file from GitHub. On first start MySQL initialises its data directory and
runs the install script before it opens port 3306, and the portal waits for
that port, so a start takes around half a minute. The JVM heap is capped at
384 MB through `JAVA_OPTS`.

The portal runs as root, as the upstream image does. Its log shows a
recurring error about the meta server of `DEV`; that is the missing config
service described above and is expected.

To move to another release, change the image tag and digest in
`contract.yaml` and the three values in `sidecars/db/apollo-release` (the
commit id is the one the tag points to), and check the version in the
`/system-info` probe. Releases before 2.1.0 publish amd64 images only.

To refresh the digests:

```bash
docker buildx imagetools inspect apolloconfig/apollo-portal:2.4.0
docker buildx imagetools inspect mysql:8.0
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
