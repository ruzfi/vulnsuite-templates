# kanboard-default-login

> Config-axis target: the same official `kanboard/kanboard` image in both
> states. The patched state changes the built-in administrator's password
> once, through the account's own password form, after the first start.

## Design
Not a version bug: it is the account the application makes for itself.
Kanboard creates its SQLite database on the first request it serves, and the
schema it lays down contains one user, `admin`, with the application
administrator role and the password `admin`. The installation instructions
name the pair and tell the operator to change it. Nothing enforces that:
neither the login form nor the JSON-RPC API asks for a new password on first
use. The official image keeps the database in `/var/www/app/data`, a
directory that is empty in the image, so every new container ends up with
`admin` / `admin` until somebody changes it.

- vulnerable: the image as it ships. vulnsuite adds the seed script and the
  probe script as one layer; no option is set. The seed step only waits for
  the database and checks that the shipped account logs in.
- patched: the same image and the same two files. The seed step signs in as
  `admin` / `admin` through the login form, opens `/user/1/password` and
  submits it with a long random password, which is what the administrator
  does in the browser. Nothing else changes: same user, same role, same
  settings, same empty board.

Kanboard has no option or environment variable for the first password, and
its API has no procedure that sets one, so the password form is the supported
way to reach the patched state. The seed step is safe to repeat: when the new
password already works it changes nothing.

What the account is worth: `admin` holds the `app-admin` role. It reads and
changes every project, task and attached file, manages users, groups and
roles, changes the application settings, downloads the whole database from
the settings pages, and the same pair authenticates every JSON-RPC API call.

Kanboard counts failed logins per account, for the form and the API alike.
After 3 failures the login form asks for a captcha, and it then refuses even
the right password without one; after 6 the account is locked for 15 minutes.
A successful API login resets the counter. The probes are ordered around
this, see below.

## Verification
HTTP probes from outside the container for everything that needs no session,
and one exec probe (`/opt/vulnsuite/vs-login-probe.sh <password>`) for the
login form, which needs the CSRF token and the session cookie of the login
page and therefore runs inside. It talks to the server over the container's
own network address, never over loopback, with the `curl` that ships in the
image.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /login` (control) | 200, the login form | the same |
| `GET /settings` without a session (control) | 302 to `/login` | the same |
| `getMe` over `/jsonrpc.php` without credentials (control) | 401 `Unauthorized` | the same |
| `getMe` as `admin` with a wrong password (control) | 401 `Unauthorized` | (not sent, see below) |
| `getMe` as `admin` / `admin` | 200, user 1 `admin`, role `app-admin` | 401 `Unauthorized`, no user record |
| `getVersion` and `getAllUsers` as `admin` / `admin` | 200, `v1.2.60`; 200, the user list | (not sent) |
| login form as `admin` / `admin` | 302 to `/dashboard` | 200 `Bad username or password`, and `/settings` with that cookie still answers 302 |
| `/settings` and `/users` with that session | 200 with the application version and database driver; 200 with `admin` as Administrator | not reachable, no session |
| create, read back and remove the project `vs-probe` over the API | created, read back by id, removed, then not found by name | (not sent) |
| `getMe` and `getVersion` with the patched password (control) | (password not set) | 200, the same record and version |
| login form, settings, user list and project round trip with the patched password (control) | (password not set) | the same results as the vulnerable column |

The 401 without credentials and the 401 for a wrong password on the
vulnerable state show the server does check credentials: the built-in pair is
what lets a client in. The settings page and the user list show the read
side, the empty project that is created and removed again shows the write
side. The probe leaves the board as it found it, so it can be repeated. No
user, role or setting is changed and the database is not downloaded.

The patched assertions are positive. `admin` / `admin` gets the server's own
401 from the API and its own `Bad username or password` from the form, while
in the same run the changed password signs in both ways and performs the same
reads and the same project round trip. That control shows the server is up
and the account exists with the same role, so the refusal is the changed
password and not a dead listener or a locked account.

Order matters because of the failed-login counter. On the vulnerable state
the one wrong-password request is followed by a successful API login, which
resets the counter before the form is used. On the patched state the two
refused attempts (API, then form) are followed by a successful API login with
the changed password, which resets the counter before the form control. The
wrong-password control is left out there to stay below the captcha threshold.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states
(2026-12-25), three times each:

| template | vulnerable | patched |
| --- | --- | --- |
| `kanboard-default-login` as published | 0/3 | 0/3 |
| `kanboard-default-login`, corrected copy | 3/3 | 0/3 |
| `kanboard-login` (info) | 3/3 | 3/3 |

The published `kanboard-default-login` posts the pair to the login form and
wants a 302 whose `Location` contains
`controller=DashboardController&action=show`. That is the address Kanboard
redirects to when URL rewriting is off. The official image ships a
`config.php` with `ENABLE_URL_REWRITE` set to true, so a successful login
answers 302 with `Location: /dashboard` and the template stays silent on a
vulnerable instance. The id is listed in `detected_by` for a corrected copy
that also accepts a `Location` ending in `/dashboard`; a refused login
answers 200 with the login page and no `Location`, so the copy is silent on
the patched state. `kanboard-login` is a fingerprint of the login page and
fires on both states, as expected.

Each patched run of the default-login template adds one failed attempt to
the counter described above. Three runs bring up the captcha on the login
form and six lock the account for 15 minutes, so repeated scans of the
patched state stay silent either way; the API login with the changed
password resets the counter.

## Building / running notes
The base is the official multi-arch `kanboard/kanboard:v1.2.60` image pinned
by its index digest, so the target runs natively on amd64 and arm64.
vulnsuite adds the two scripts as one layer on top; nothing is compiled and
nothing is downloaded.

The image declares `/var/www/app/data` as a volume. The database is created
there on the first request of every fresh container, which is what gives
each run the shipped account. The image also listens on 443 with a
certificate it generates at start; the target declares port 80 only.

The password the patched state sets appears in
`files/common/vs-seed.sh` and in the patched probes of `contract.yaml`
(the `Authorization` header is `admin:<password>` in Base64). Change all
three together to use another one.

To refresh the base digest:

```bash
docker buildx imagetools inspect kanboard/kanboard:v1.2.60
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
