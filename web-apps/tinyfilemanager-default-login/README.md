# tinyfilemanager-default-login

> Config-axis target: the same build of Tiny File Manager in both states.
> The patched state adds one file, `config.php`, that replaces the two
> password hashes the release ships.

## Design
Not a version bug: it is the pair of accounts the single PHP file carries in
its own source. `tinyfilemanager.php` starts with

| account | password | rights |
| --- | --- | --- |
| `admin` | `admin@123` | everything |
| `user` | `12345` | listed in `$readonly_users`, so read-only |

and the project's Dockerfile copies that file to `index.php` unchanged, so
an installation is open with the published pairs until somebody replaces
the hashes. The application offers two places to do that: edit
`$auth_users` in the file, or put a `config.php` next to it, which is
included after the defaults and overrides them.

- vulnerable: the release file as it ships, served by PHP's built-in server
  the way the project's Dockerfile does it. Next to it sits one marker file
  with an unguessable name (`vs-marker-9d3f1a6c52e8.txt`).
- patched: the same build plus `config.php`, which sets `$auth_users` to the
  same two names with bcrypt hashes of long random passwords. Nothing else
  changes: same accounts, same read-only list, same served directory.

What the admin account is worth: the served directory is the web root
(`$root_path` defaults to the document root), so the session can list,
read, upload, edit and delete everything in it, `index.php` included, and an
uploaded `.php` file is run by the same server, as root in this image. No
file is uploaded and nothing is run by the probes.

The built-in server hands out any file under the web root to a client that
knows its name, with or without a session. That is how this layout behaves
upstream and it is the same in both states, so the probes do not treat
reading the marker's content as proof. What the login guards is the listing
(the marker's name) and every write.

## Verification
Two HTTP probes from outside the container, then one exec probe
(`/opt/vulnsuite/vs-login-probe.sh`). The login needs the session cookie and
the form token of the page before it, which is why it runs inside. It talks
to the server over the container's own network address, never over loopback,
with the `curl` that ships in the base image.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /` (control) | 200, the login form of version 2.6 | the same |
| `GET /?p=` without a session (control) | 200, the login form, marker name absent | the same |
| login as `admin` with a wrong password (control) | 302, then `Login failed. Invalid username or password` and the login form | the same |
| login as `admin` / `admin@123` | 302, then `You are logged in` and the file list with the marker | 302, then `Login failed. Invalid username or password`, the login form, no marker |
| create and delete `vs-probe.txt` in that session | 302 each, the file is listed after the first and gone after the second | (not sent) |
| login as `user` / `12345` | 302, then `You are logged in` and the file list with the marker | 302, then `Login failed. Invalid username or password`, the login form, no marker |
| the same create and delete in that session | 200 each and the file never appears: the account is read-only | (not sent) |
| login as `admin` with the patched password (control) | (password not set) | 302, then `You are logged in` and the file list with the marker |

The refused wrong password on the vulnerable state shows the server does
check credentials: the shipped pairs are what lets a client in. The file
that is created and removed again shows the write side, and the probe leaves
the served directory as it found it, so it can be repeated.

The patched assertions are positive. Both shipped pairs get the
application's own failure message and the login form, while in the same run
the configured password signs in and lists the same directory. That control
shows the server is up, the account exists and the marker is there, so the
refusal is the changed password and not a dead listener or an empty
directory.

Every login attempt costs one second (the application sleeps before it
checks the password); there is no lockout, so the probes and any scanner can
be repeated freely.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 against both states, three
times each (2026-12-25):

| template | vulnerable | patched |
| --- | --- | --- |
| `tiny-filemanager-default-login` (`http/default-logins/tiny-file-manager-default-login.yaml`) | 0/3 | 0/3 |
| `tiny-file-manager-unauth` | 0/3 | 0/3 |
| `tiny-file-manager` (info, panel) | 3/3 | 3/3 |

The default-login template does the right thing on the wire: it takes the
form token from `/`, posts `admin` / `admin@123` with it and follows the
redirect, and on the vulnerable state it does get signed in. Its matcher
then wants three words in the page, `You are logged in`,
`Tiny File Manager` and `admin`. Older releases printed the name of the
signed-in account in the navigation bar; 2.6 does not, so the third word is
never there and the template stays silent. A local copy with that one word
removed fired 3/3 on the vulnerable state and 0/3 on the patched one.

`tiny-file-manager-unauth` looks for an instance with authentication
switched off, which is a different finding; both states show the login
form, so it is rightly silent. The panel template is a fingerprint and fires
on both, as expected.

## Building / running notes
The official `tinyfilemanager/tinyfilemanager` image is published for amd64
only, so the target rebuilds it from the project's own Dockerfile at the 2.6
tag: the same base (`php:7.4-cli-alpine`, here pinned as the multi-arch
`php:7.4.33-cli-alpine3.16` by its index digest), the same two packages, the
`zip` extension, and `php -S 0.0.0.0:80` in `/var/www/html`. It runs
natively on amd64 and arm64. `tinyfilemanager.php` is downloaded from the
commit the 2.6 tag points to and checked against a SHA-256. The two `apk`
packages come from the Alpine 3.16 repositories, a branch that is past its
end of life and no longer receives updates.

`src/site/` is copied into the web root. It holds the marker file, and the
patched state overlays `config.php` into it before the build.

`config.php` holds bcrypt hashes, not passwords. The admin password they
belong to appears in the patched probe of `contract.yaml`; the one of `user`
is not kept anywhere. To use another one:

```bash
docker run --rm php:7.4.33-cli-alpine3.16 php -r 'echo password_hash("<new password>", PASSWORD_BCRYPT), "\n";'
```

To refresh the base digest:

```bash
docker buildx imagetools inspect php:7.4.33-cli-alpine3.16
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
