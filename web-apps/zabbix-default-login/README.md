# zabbix-default-login

> Config-axis target: the same official Zabbix 7.0.33 images in both states
> (`zabbix/zabbix-web-nginx-mysql`, with `zabbix/zabbix-server-mysql` and
> MySQL 8.0 as sidecars). The patched state changes the password of the
> built-in `Admin` account once, through `user.update`.

## Design
Not a version bug. The schema Zabbix server creates on first start contains
the user `Admin` with the password `zabbix` and the `Super admin role`. What
the pinned release does with that account was checked here before writing the
probes:

- Web interface: `POST /index.php` with `name=Admin`, `password=zabbix`
  answers 302 to `zabbix.php?action=dashboard.view`. No page asks for a new
  password.
- API: `user.login` with the same pair returns a session token that is
  accepted on every method, reads and writes.

So anyone who reaches the frontend with the shipped pair is the monitoring
administrator.

- vulnerable: the stack as it ships. The seed only waits until the schema
  exists and the frontend accepts a login.
- patched: the same images and the same seed script, called with
  `change-password`. It signs in as `Admin` / `zabbix` and calls `user.update`
  for user id 1 with `current_passwd` and a long random `passwd`, which is
  what the profile page does. The user name, its role, its groups and every
  setting are untouched.

The images have no setting or environment variable for the initial `Admin`
password, which is why the change is a seed step and not configuration.

Creating the 7.0 schema takes longer than one seed step may run.
`vs-wait.sh` therefore waits up to about 90 seconds and always succeeds; it
is listed eight times ahead of `vs-seed.sh`, which fails if the frontend is
still not ready.

## Verification
The HTTP probes are sent to port 8080 from outside the container.
`/opt/vulnsuite/vs-login-probe.sh <password>` runs inside the frontend
container, signs in to the API as `Admin` with the given password and prints
one line per step, because the later steps need the session token of the
first.

| request | vulnerable (shipped password) | patched (password changed) |
| --- | --- | --- |
| `apiinfo.version` (control) | 200, `7.0.33` | the same |
| `user.login` as `Admin` with a wrong password (control) | error -32500, `Incorrect user name or password or account is temporarily blocked.` | (not sent) |
| `user.login` as `Admin` / `zabbix` | a 32 character session token | error -32500, the same message, no `result` |
| `POST /index.php` as `Admin` / `zabbix` | 302 with a `zbx_session` cookie | 200, no `Location`, the same message in the page |
| `vs-login-probe.sh zabbix` | the six lines below | `login: rejected (Incorrect user name or password or account is temporarily blocked.)` |
| `user.login` with the patched password (control) | (password not set) | a 32 character session token |
| `POST /index.php` with the patched password (control) | (password not set) | 302 with a `zbx_session` cookie |
| `vs-login-probe.sh` with the patched password (control) | (password not set) | the six lines below |

The six lines of an accepted session:

```
login: accepted
role: Admin = Super admin role (type 3)
authentication settings: readable
global macro: created
global macro: deleted
global macro: none left
```

The vulnerable probes show what the finding means: the well-known pair is
the super administrator. `user.get` returns the account with its role and
role type 3 (Super admin), `authentication.get` is a method only a super
administrator may call, and the session is accepted for a write. The write
is one global macro `{$VS_PROBE}`, deleted again in the same run; the last
line shows none is left. No host, user, script or setting is touched. The
wrong-password control shows the frontend does check the password, so the
token is the default pair and not guest access.

The patched assertions are positive: Zabbix's own refusal for `Admin` /
`zabbix` on the API and on the login form, and in the same run the changed
password signing in on both and doing everything the default pair did on the
vulnerable state. Those controls show the stack is up and `Admin` exists and
is still the super administrator, so the refusal is the changed password and
not a dead database or a missing account.

Zabbix blocks an account for 30 seconds after five failed logins in a row,
and a blocked account is refused even with the right password. The patched
probes make three failed attempts and then sign in with the changed
password, which sets the counter back to zero, so a verify run never leaves
the account blocked. A failed attempt on the login form also answers with a
`zbx_session` cookie (a guest session), which is why the form probe on the
patched state is asserted on the status, the missing `Location` and the
message, not on the cookie.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:zabbix-default-login` fires on the vulnerable state (3/3,
  reporting `Admin` / `zabbix` on `/index.php`) and stays silent on the
  patched one (0/3). It posts the pair to `/index.php` and `/zabbix/index.php`
  and wants a 302 whose headers name `zabbix.php?action=dashboard.view`; the
  patched frontend answers 200 with the login page. The second path does not
  exist in this image (404). Each patched run adds one failed attempt to the
  counter described above (3 after the three runs); the changed password
  still signed in afterwards.

## Building / running notes
All images are official and multi-arch (linux/amd64, linux/arm64 and
others), pinned by their index digests, so the target runs natively on both.
Only the three scripts are added to the frontend image. MySQL runs without
the binary log and with relaxed flushing, only to shorten the schema
creation; expect about two minutes on a fast host before the seed completes.
The frontend listens on 8080 as the image's own non-root user and needs no
extra capability.

To refresh the digests, run `docker buildx imagetools inspect` on
`zabbix/zabbix-web-nginx-mysql:alpine-7.0.33`,
`zabbix/zabbix-server-mysql:alpine-7.0.33` and `mysql:8.0`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
