# apache-dolphinscheduler-default-login

> Config-axis target: the same official
> `apache/dolphinscheduler-standalone-server:3.2.2` image in both states. The
> patched state changes the password of the built-in administrator once,
> through `users/update`.

## Design
Not a version bug. The schema every DolphinScheduler installation starts
from (`dolphinscheduler_h2.sql` here, the MySQL and PostgreSQL files carry
the same row) inserts one user: `admin`, type `ADMIN_USER`, with the MD5 of
`dolphinscheduler123` as password. The installation guides name that pair as
the login, and the console never asks for a new one. A deployment that
stopped after the quick start accepts it from anyone who reaches the API
port.

The account is the platform administrator: users, tenants, access tokens,
data sources with their credentials, every project. Workflows are made of
tasks, and a shell task is a script the worker runs as the operating system
user of the workflow's tenant. That was checked once by hand on the pinned
image before writing the probes: logged in with the shipped pair, a project
and a one-task workflow with the script `id; hostname` were created, set
online and started, and the task log showed `uid=0(root)` a second later
(the `default` tenant of the standalone server runs tasks as the user the
server runs as). So the login is command execution on every worker. The
probes themselves do not do this, see below.

- vulnerable: the image as it ships. The seed only waits until the login
  route answers.
- patched: the same image and the same seed script, called with
  `change-password`. It logs in with the shipped pair and posts the admin
  record with a new password to `users/update`, the request the user
  management page sends. Name, e-mail, tenant and state are sent unchanged.
  The server drops the sessions of a user whose password changes, so the
  session the seed used ends with that request.

The image has no setting or environment variable for the initial
administrator password, which is why the change is a seed step and not
configuration. The standalone server keeps its data in an in-memory H2
database, so the change lasts as long as the container process; the seed
runs on every start.

The only setting added to both states is `JAVA_OPTS`, see the notes at the
end.

## Verification
The login answers with a session id (in the body and as a cookie) that later
requests must present, and separate HTTP probes do not share a cookie. So the
login itself is asserted by HTTP probes from outside the container, and the
chain "log in, then use the session" by `vs-probe.sh`, which runs `curl`
inside the container against the same port and prints one line per step.

| request | vulnerable (image default) | patched (password changed) |
| --- | --- | --- |
| `GET /actuator/health` (control) | 200, `UP`, API, H2 and worker up | the same |
| `GET /users/get-user-info` without a session (control) | 401 | the same |
| `GET /users/get-user-info` with a made-up session id (control) | 401 | (not sent) |
| `POST /login` as `admin` with a wrong password (control) | code 10013, no session id | (not sent) |
| `POST /login` as `admin` / `dolphinscheduler123` | code 0 `login success` with a session id | code 10013 `user name or password error`, no session id, no cookie |
| `vs-probe.sh dolphinscheduler123` | session issued, then the five lines below | `login: refused: 10013 user name or password error` and nothing else |
| `POST /login` with the patched password (control) | (password not set) | code 0 `login success` with a session id |
| `vs-probe.sh` with the patched password (control) | (password not set) | session issued, then the five lines below |

All paths are under `/dolphinscheduler`. The login route answers HTTP 200 for
both outcomes and carries the result in the JSON `code`, so those probes
assert on the body. The order of the trailing `success` and `failed` fields
of a response differs from one start of the server to the next, so no
assertion depends on it.

What `vs-probe.sh` does once a session is issued:

1. `GET /users/get-user-info` without the session: 401.
2. The same with the session: user 1, `admin`, `ADMIN_USER`.
3. `GET /users/list-paging`: one user in total, the same account. The server
   answers this route for administrators only.
4. `GET /worker-groups/all`: `["default"]`, the group a workflow started with
   this session would run on.
5. `POST /signOut`, then `get-user-info` with the same session: 401.

Every request is a read except the sign-out of the probe's own session. No
user, tenant, token, project or workflow is created or changed and nothing
is started. The no-session, made-up-session and wrong-password controls show
the server does check credentials, so the session is the default pair and
not anonymous access.

The patched assertions are positive: the server's own refusal for
`admin` / `dolphinscheduler123` on the login route, seen from outside and
from inside, and in the same run the changed password logging in and reading
the same three things. Those controls show the server is up and the `admin`
account exists and is still the administrator, so the refusal is the changed
password and not a dead listener or a missing account.

This release has no login lockout: after the scanner runs and a dozen more
wrong passwords the changed password still logged in.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:dolphinscheduler-default-login` | 3/3 | 0/3 |

`dolphinscheduler-default-login` posts
`userName=admin&userPassword=dolphinscheduler123` to `/dolphinscheduler/login`
and wants a 200 whose body has `"msg":"login success"` and `"sessionId":`.
The patched server answers the same request with code 10013 and no session
id. A run of every template tagged `dolphinscheduler` reported nothing else
on the vulnerable state.

## Building / running notes
The base is the official multi-arch image pinned by its index digest, so the
target runs natively on amd64 and arm64. It is large: about 1.2 GB compressed
and 2.7 GB on disk, hence the `heavy` tag. Only the two scripts are added.
The standalone server is one JVM with the API, master, worker and alert
servers, an embedded ZooKeeper and the in-memory H2 database, running as the
image's own user (root). It needs no extra capability and runs with
`no-new-privileges`.

The image starts the JVM with a 4 GB heap (`bin/jvm_args_env.sh`). Both
states set `JAVA_OPTS`, which the start script uses in place of that file,
to a 1 GB heap; the container then uses about 1.3 GB. Startup takes about a
minute on a fast host.

The password can be at most 20 characters in this release (`users/update`
answers `user's password length error` otherwise), which is why the patched
password is shorter than in the sibling targets.

To refresh the digest:

```bash
docker buildx imagetools inspect apache/dolphinscheduler-standalone-server:3.2.2
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
