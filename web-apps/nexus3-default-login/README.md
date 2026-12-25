# nexus3-default-login

> Config-axis target: the same official `sonatype/nexus3:3.16.2` image in
> both states. The patched state changes the password of the built-in
> administrator once after the first start.

## Design
Not a version bug. A fresh data directory of this release contains two
users, `anonymous` and `admin`, and `admin` holds the `nx-admin` role with
the password `admin123`. The release has no first-login wizard and never
asks for a new password, so the pair works until an operator changes it.
What the pinned release does with it was checked here before writing the
probes: the web interface and HTTP basic authentication on the REST routes
both accept it, and the server's own health check reports the unchanged
password as a failing check.

- vulnerable: the image as it ships. The seed only waits until the REST API
  answers.
- patched: the same image and the same seed script, called with
  `change-password`. It stores a one-line script through the script API
  (`security.securitySystem.changePassword("admin", args)`), runs it once
  with a long random password as the argument, and deletes the script
  again with the new password. `changePassword` is the server's own
  security API for this. The user name, the roles, the repositories and
  every setting are untouched.

This release has no property or environment variable for the initial
administrator password, and no REST route to change one, which is why the
change is a seed step and uses the script API.

Anonymous access is enabled by default in this release and is left that way
in both states: it is a different setting from the administrator password,
and it only grants read access to repository content.

## Verification
All probes are HTTP requests to port 8081 from outside the container. Basic
authentication carries the credentials, so no probe depends on a cookie from
an earlier one.

| request | vulnerable (image default) | patched (password changed) |
| --- | --- | --- |
| `GET /service/rest/v1/status` (control) | 200, `Server: Nexus/3.16.2-01 (OSS)` | the same |
| `GET /service/rest/v1/script` without credentials (control) | 403 | the same |
| `GET /service/rest/v1/script` as `admin` with a wrong password (control) | 401 with a basic challenge | (not sent) |
| `GET /service/rest/atlas/system-information` as `admin` with a wrong password (control) | 401 | the same |
| `GET /service/rest/atlas/system-information` as `admin` / `admin123` | 200, version and edition | 401 with a basic challenge |
| `GET /service/rest/v1/tasks` as `admin` / `admin123` | 200, the cleanup task | 401 |
| `GET /service/metrics/healthcheck` as `admin` / `admin123` | 500, `Default Admin Credentials` unhealthy | 401 |
| `POST /service/rest/v1/script` name `vs-probe` as `admin` / `admin123` | 204 | 401 with a basic challenge |
| `GET`, `DELETE /service/rest/v1/script/vs-probe`, `GET /service/rest/v1/script` as `admin` / `admin123` | 200 script returned, 204, 200 empty list | (not sent) |
| `GET /service/rest/atlas/system-information` with the patched password (control) | (password not set) | 200, version and edition |
| `GET /service/rest/v1/tasks` with the patched password (control) | (password not set) | 200, the cleanup task |
| `GET /service/metrics/healthcheck` with the patched password | (password not set) | 200, `Default Admin Credentials` healthy |
| `GET /service/rest/v1/script` with the patched password (control) | (password not set) | 200, empty list |

The vulnerable probes show what the finding means: the well-known pair is
the repository administrator. The system information, the task list, the
metrics routes and the script API all need administrator privileges
(anonymous gets 403 or 401 on them), and the account is accepted for a
write. The write is one stored script named `vs-probe` whose content is the
literal `1`; it is read back and deleted in the same run and never
executed, and the last probe shows the script list is empty afterwards. No
user, repository, component or setting is touched. The no-credentials and
wrong-password controls show the server does check credentials, so the 200
is the default pair and not anonymous access.

The health check is the product's own statement about the state: with the
shipped password its `Default Admin Credentials` check fails with "The
default admin credentials have not been changed" (which is also why the
route answers 500), and after the change the same check is healthy and the
route answers 200.

The patched assertions are positive: Nexus' own 401 for `admin` /
`admin123` on three reads and on a write, and in the same run the changed
password reading the system information, the task list and the health
check. Those controls show the server is up and the `admin` account exists
and is still the administrator, so the refusal is the changed password and
not a dead listener or a missing account. The empty script list shows that
the refused write created nothing and that the seed removed its own script.

Nexus has no login lockout in this release, so the failed attempts in the
probes and in a scanner run do not change the result of later ones.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:nexus-default-login` fires on the vulnerable state (3/3,
  reporting `admin` / `admin123`) and stays silent on the patched one
  (0/3). It posts the base64-encoded pair to `/service/rapture/session`,
  the login call of the web interface, and wants a 204 with a `Server:
  Nexus` header and an `NXSESSIONID` cookie; the patched server answers 403
  without a cookie. After the three patched runs the changed password still
  listed the scripts. The verify probes do not use that route.

## Building / running notes
The `sonatype/nexus3` images of this release line are `linux/amd64` only,
so the contract declares `requires.arch: [amd64]` with emulation enabled.
The first boot is slow under emulation (between one and two minutes on the
arm64 host used here), so the healthcheck allows 420s on
`/service/rest/v1/repositories`. The seed needs `curl`, present in the
image, and writes no file. The JVM options are the image's defaults with a
smaller heap. The target needs no extra capability and runs with
`no-new-privileges`.

To refresh the digest:

```bash
docker buildx imagetools inspect sonatype/nexus3:3.16.2
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
