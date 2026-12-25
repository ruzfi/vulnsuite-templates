# gitblit-default-login

> Config-axis target: the same Gitblit GO build from the upstream release
> archive in both states. The states differ in one line of `users.conf`:
> the `admin` account's password.

## Design
Not a version bug. Gitblit GO keeps its accounts in `data/users.conf`, and
the copy in the release archive holds one account: `admin` with the password
`admin` and the `#admin` role. The setup guide names that pair as the
default administrator credentials. Nothing asks for a change at first start
or first login, so a server unpacked and started as the guide shows accepts
the pair from anyone who reaches the web port.

The administrator can create, edit and delete repositories, users and
teams, and reads every repository on the server whatever its access
restriction.

| file | vulnerable (`src/`) | patched (`files/patched/`) |
| --- | --- | --- |
| `users.conf` | the archive's file, byte for byte (`password = admin`) | the same file with the password set to a long random value |

The patched state is the plain remediation: the account keeps its name and
roles, and the web interface and the RPC servlet stay reachable and working.
Only the well-known pair stops opening them.

What the build changes against the archive's `gitblit.sh`, in both states,
all as command line options and none of them in the data folder:

| setting | shipped | this target | why |
| --- | --- | --- | --- |
| `server.httpPort` | 0 (off) | 8080 | a plain HTTP listener for the probes and scanners |
| `server.httpsPort` | 8443 | 0 (off) | no self-signed certificate to generate and trust |
| `git.sshPort` | 29418 | 0 (off) | see Building / running notes |

The upstream container image makes the first two changes as well. Password
storage is as shipped: the file holds the password in plain text until the
first successful login, after which Gitblit rewrites the entry with a
PBKDF2 hash and adds a cookie value. That happens in both states and is why
the probes compare the files kept at build time and not the live file.

## Verification
HTTP probes from outside the container use the RPC servlet, which takes
HTTP Basic credentials and answers `GET_USER` with the caller's own user
record. The web login is a form post that answers with a redirect and a
session cookie, and the HTTP probes keep no cookie between requests, so
that path is exercised by `/opt/vs/vs-login.sh` inside the container: it
posts the pair to the login form, keeps the cookies and requests the users
page, which lists accounts with their edit links only for an administrator.

| request | vulnerable | patched |
| --- | --- | --- |
| user file of the build against the archive's copy | identical, `password = admin` | one line differs, the password |
| `GET /` (control) | 200, the Gitblit page of the pinned release | the same |
| `GET /rpc/?req=GET_USER` without credentials (control) | 403 | 403 |
| `GET_USER` as `admin` with a wrong password (control) | 403 | (not sent) |
| `GET_USER` as `admin` / `admin` | 200, `"username":"admin"` with `"canAdmin":true` | 403 |
| form login as `admin` with a wrong password, then the users page (control) | redirect back to the login page instance, no user list | (not sent) |
| form login as `admin` / `admin`, then the users page | redirect to `/`, the user list | redirect back to the login page instance, no user list |
| `GET_USER` with the patched password (control) | (password not set) | 200, `"username":"admin"` with `"canAdmin":true` |
| form login with the patched password, then the users page (control) | (password not set) | redirect to `/`, the user list |

The vulnerable probes show what the finding means: the well-known pair is
the administrator, on both ways in. The 403 without credentials and with a
wrong password shows the servlet does check credentials. Every request is a
read. No repository, user or team is created or changed, so the probes can
be repeated. A successful login makes Gitblit store the password hash, which
does not change what any later request sees.

The patched assertions are positive: the servlet's own 403 and the form's
redirect back to the login page for `admin` / `admin`, and in the same run
the changed password reading the same record and the same page. Those
controls show the server is up and the `admin` account exists and is still
the administrator, so the refusal is the changed password and not a dead
listener or a missing account. The failed attempts of the probes and of
three scanner runs did not lock the account: the changed password logged in
afterwards.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:gitblit-default-login` | 3/3 | 0/3 |
| `nuclei:gitblit-panel` (info) | 3/3 | 3/3 |

`gitblit-default-login` posts `admin` / `admin` to the login form and wants
a 302 with an empty body that sets both a `JSESSIONID` and a `Gitblit`
cookie. The patched server answers the same post with a 302 back to the
login page and no `Gitblit` cookie. After the three patched runs the changed
password still logged in. `gitblit-panel` is a fingerprint and reads the
version from the page, so it fires on both states as expected. The verify
probes assert on the RPC user record and the users page, not on the cookies
of the login answer.

## Building / running notes
The upstream `gitblit/gitblit` images are `linux/amd64` only, so this target
builds from the release archive instead. The base is the official multi-arch
`eclipse-temurin:8-jre` image pinned by its index digest in `src/Dockerfile`
(Java 8 is what the upstream image runs), and the archive is downloaded from
the GitHub release and checked against `src/SHA256SUMS`, the sum the release
publishes. The target builds and runs natively on amd64 and arm64.

The SSH transport is switched off because of arm64: at first start Gitblit
generates its SSH host keys and sets their file mode through the JNA 4.1.0
library in the archive, which has no linux-aarch64 native part, and the
failure takes the whole web application down (every request answers 503).
The option is set on both architectures so the target is the same
everywhere. The finding is unaffected: the account and the web interface
are as shipped. Logins over the SSH transport are not part of this target.

The git daemon (port 9418, anonymous, as shipped) runs in the container but
is not published. The process runs as the unprivileged user `gitblit`, needs
no extra capability and runs with `no-new-privileges`. The container used
about 370 MB of memory when idle and starts in a few seconds. All data lives
in the container, so every start is a fresh instance.

To refresh the base digest:

```bash
docker buildx imagetools inspect eclipse-temurin:8-jre
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
