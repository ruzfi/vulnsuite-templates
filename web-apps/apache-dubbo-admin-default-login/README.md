# apache-dubbo-admin-default-login

> Config-axis target: the same official `apache/dubbo-admin` image in both
> states, with a ZooKeeper sidecar as registry. The patched state sets
> `admin.root.user.password` and `admin.check.signSecret` to private values.

## Design
Not a version bug. The console has one account, and its name and password
are two lines of the `application.properties` packed into the release:
`admin.root.user.name=root` and `admin.root.user.password=root`. The same
file carries `admin.check.signSecret`, the key the console signs its login
tokens with, and that value is identical in every copy of the release. The
documented way to start the image only sets the three registry addresses, so
a console started that way keeps both.

Either secret is enough on its own. The password logs in through
`GET /api/dev/user/login`. The signing secret lets anyone build a token
without ever logging in: the token is an HS512 JWT with the claims `sub`,
`iat` and `exp`, and the console accepts any token whose signature and
expiry check out.

Both states run the pinned image with `admin.registry.address`,
`admin.config-center` and `admin.metadata-report.address` pointing at the
sidecar, passed as environment variables the way the project's README shows.

- vulnerable: nothing else is set, so the shipped account and the shipped
  signing secret are in force.
- patched: `admin.root.user.password` and `admin.check.signSecret` are set
  to private values the same way. The account name, the registry and every
  other setting are untouched. (Both values are written in the contract and
  so are public; they stand in for values an operator chose.)

Changing only the password would leave the console open to an offline-signed
token, which is why the patched state changes both.

The seed step of each state logs in with that state's password and waits
until the console lists itself in `/api/dev/applications`. The console
registers a mock service in the registry at start and the application view
fills in a few seconds after the HTTP port answers; the wait only makes the
verify output stable.

## Verification
The HTTP probes are sent to port 38080 from outside the container. A token
is different on every login, so the two-step flow (log in, then use the
token in the `Authorization` header) is done by `files/common/vs-probe.sh`,
run inside the container with the `curl` and `python3` the image ships. The
script also signs a token itself with the shipped secret, without logging
in, and tries it.

| request | vulnerable (shipped secrets) | patched (both changed) |
| --- | --- | --- |
| `GET /` (control) | 200, the console page | the same |
| `GET /api/dev/applications`, no token (control) | 403 | the same |
| same, with a garbage token (control) | 401 | (in the script) |
| login as `root` with a wrong password (control) | 401, no token | (not sent) |
| login as `root` / `root` | 200, an HS512 JWT | 401, no token |
| script with `root`: token signed offline with the shipped secret | accepted, application list readable | 401 |
| script with `root`: log in and use the token | token issued; applications, services and override rules readable | `refused: 401` |
| login with the new password (control) | (password not set) | 200, an HS512 JWT |
| script with the new password (control) | (password not set) | offline token still 401; token issued; the same three reads succeed |

The vulnerable probes show what the finding means: the well-known pair, and
separately a token nobody was issued, both read governance data that a
request without a token cannot. The no-token, garbage-token and
wrong-password controls show that the console does check, so the 200 is the
shipped secret and not open access. The probes only read: no rule is
created or changed and no service is invoked.

The patched assertions are positive: the console's own 401 for `root` /
`root` and for the offline-signed token, and in the same run the new
password logging in and reading the same three lists. So the refusal is the
changed secrets and not a dead listener or a lost registry.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25):

| template | vulnerable | patched |
| --- | --- | --- |
| `dubbo-admin-default-login` (`http/default-logins/apache/dubbo-admin-default-login.yaml`) | 0/3 | 0/3 |

The template sends `guest` / `guest` and `root` / `root` as HTTP basic
authentication to `/` and wants the page of the older console: the title,
a `/sysinfo/versions` link and a logout link carrying the user name. This
console serves a single-page application at `/` to everyone (the title
matches, the other two words are not there) and authenticates through
`/api/dev/user/login`, so the template is silent in both states. A run of
the whole `http/default-logins` directory and of the `dubbo` tag against
the vulnerable state reported nothing either.

A check for this target requests
`/api/dev/user/login?userName=root&password=root`, wants a 200 whose body is
a JWT, and confirms it by sending that token in the `Authorization` header
(no `Bearer` prefix) to `/api/dev/applications`, which answers 200 with a
JSON array. A local copy of the template extended that way fired 3/3 on the
vulnerable state and 0/3 on the patched one, where the new password still
logged in afterwards.

## Building / running notes
The base is the official `apache/dubbo-admin:0.6.0` image pinned by digest.
It is published for `linux/amd64` only (about 1 GB on disk); on an arm64
host it runs under emulation, where the console needs roughly a minute to
answer. Nothing is built. The ZooKeeper sidecar image is multi-arch.
`JAVA_OPTS` and `JVMFLAGS` only keep the heaps modest. The console is at
`/` on port 38080; the page loads one chart script from a public CDN, the
API does not depend on it.

To refresh the digests:

```bash
docker buildx imagetools inspect apache/dubbo-admin:0.6.0
docker buildx imagetools inspect zookeeper:3.5.9
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
