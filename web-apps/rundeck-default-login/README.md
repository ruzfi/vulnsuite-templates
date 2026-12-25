# rundeck-default-login

> Config-axis target: the same official `rundeck/rundeck:5.8.0` image in
> both states. The patched state replaces the passwords in the image's
> `realm.properties`.

## Design
Not a version bug. The Community image authenticates against a Jetty
property file, `/home/rundeck/server/config/realm.properties`, and the copy
in the image holds two accounts: `admin` with the password `admin` and the
roles `user` and `admin`, and `user` with the password `user` and the role
`user`. The file calls them temporary accounts, but nothing asks for a
change and no environment variable of the image sets them, so a container
started as the quick start shows accepts both pairs from anyone who reaches
port 4440.

The shipped `admin.aclpolicy` gives the `admin` role every action in every
project and in the application scope. The account can create projects, add
nodes, read and write the key storage, create API tokens, and define jobs
and ad hoc commands, which Rundeck runs on its own host and on the nodes it
manages. The login is therefore command execution.

| state | what differs | effect |
| --- | --- | --- |
| vulnerable | nothing; the image as it ships | `admin` / `admin` logs in as administrator |
| patched | `files/patched/realm.properties` replaces the file; it is the image's file with the two password fields changed to long random values | both shipped pairs are refused, the new administrator password works |

The patched file changes both accounts and not only the administrator. The
`user` account has no ACL policy in the image and reaches almost nothing
(its own user record and the version in the system information), but a
state that still accepted `user` / `user` would not be free of default
credentials. User names, roles and every other setting are unchanged.

Both states set `RUNDECK_GRAILS_URL` to an empty value. The image's default
is `http://127.0.0.1:4440`, which Rundeck writes into the links and the
script base of every page, so the web interface breaks in a browser as soon
as the port is published under another number. With the value empty Rundeck
takes scheme, host and port from each request. Login redirects follow the
request either way.

Both states also overlay `files/common/vs-login.sh`, the helper the seed
step and the session probes call. It changes nothing in the server.

## Verification
Rundeck's login is a form post that answers with a redirect and a session
cookie, and the HTTP probes keep no cookie between requests. The probes
from outside the container therefore assert on the redirect, and the reads
that need the session are made by `vs-login.sh` inside the container: it
posts the pair to `/j_security_check`, keeps the cookie, and prints the
redirect target and the answers of three API routes.

| request | vulnerable (image default) | patched (passwords changed) |
| --- | --- | --- |
| `GET /user/login` (control) | 200, the login page of the pinned build | the same |
| `GET /api/14/system/acl/` without a session (control) | 403, `(unauthenticated) is not authorized` | the same |
| `POST /j_security_check` as `admin` with a wrong password (control) | 302 to `/user/error` | (not sent) |
| session for `admin` with a wrong password: user record, system ACLs, user list (control) | three times 403 unauthenticated | (not sent) |
| `POST /j_security_check` as `admin` / `admin` | 302 to `/` with a session cookie | 302 to `/user/error` |
| session for `admin` / `admin`: user record, system ACLs, user list | 200 `"login":"admin"`, 200 ACL directory, 200 list | three times 403 unauthenticated |
| `POST /j_security_check` as `user` / `user` | (not sent) | 302 to `/user/error` |
| `POST /j_security_check` with the patched administrator password (control) | (password not set) | 302 to `/` with a session cookie |
| session for the patched administrator password (control) | (password not set) | 200, 200, 200 as above |

The vulnerable probes show what the finding means: the well-known pair is
the administrator. The system ACL listing and the list of all users are
answered only for the `admin` role (the shipped `user` account gets 403 on
both), so the 200 is not just a valid session. Every request is a read. No
project, job, node, key or token is created and nothing is executed. The
no-session and wrong-password controls show the server does check
credentials.

The patched assertions are positive: Rundeck's own redirect to the error
page for both shipped pairs and its 403 for a session opened with
`admin` / `admin`, and in the same run the changed password logging in and
reading the same three routes. Those controls show the server is up and the
`admin` account exists and is still the administrator, so the refusal is
the changed password and not a dead listener or a missing account.

The login page answers before the application has finished starting, so
the healthcheck waits for the API's 403 and a seed step then waits for the
login endpoint. The property file login has no lockout, so the failed
attempts of the probes and of a scanner run do not change later results.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:rundeck-default-login` | 3/3 | 0/3 |

`rundeck-default-login` posts `admin` / `admin` to `/j_security_check`,
then requests `/menu/home` with the session cookie and wants a 200 whose
body contains `/user/logout` and `Hi admin`. The patched server redirects
that second request to the login page. After the three patched runs the
changed password still logged in. The verify probes do not request
`/menu/home`.

## Building / running notes
The `rundeck/rundeck` images are `linux/amd64` only, so the contract
declares `requires.arch: [amd64]` with emulation enabled. Rundeck starts
slowly under emulation (three to four minutes on the arm64 host used here,
most of it the first database migration), which is why the healthcheck
allows 600s. The container used about 1.5 GB of memory when idle. The image
is about 1 GB uncompressed. It runs as the unprivileged user `rundeck`,
needs no extra capability and runs with `no-new-privileges`. The embedded
H2 database lives in the container, so every start is a fresh instance.

To refresh the digest:

```bash
docker buildx imagetools inspect rundeck/rundeck:5.8.0
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
