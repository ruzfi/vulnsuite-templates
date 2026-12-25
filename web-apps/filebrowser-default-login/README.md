# filebrowser-default-login

> Config-axis target: the same official `filebrowser/filebrowser` image in
> both states. The patched state sets one environment variable,
> `FB_PASSWORD`, so the first user is created with a password other than the
> built-in one.

## Design
Not a version bug in the usual sense: it is the account the server makes for
itself. When File Browser starts and finds no database it runs its quick
setup, which creates the database and one administrator named `admin`. Which
password that account gets depends on the release:

| release | first user created by the quick setup |
| --- | --- |
| up to and including 2.32.0 | `admin` with the fixed password `admin` |
| 2.32.1 and later | `admin` with a random password, printed once in the server log |

The official image keeps its database at `/database.db`, a file the image
does not contain, so a new container of an affected release always goes
through the quick setup and ends up with `admin` / `admin` until somebody
changes it. This target pins 2.32.0, the last release with the fixed
pair.

- vulnerable: the image as it ships. vulnsuite adds two files as one layer,
  a marker file in the served directory (`/srv/vs-marker.txt`) and the probe
  script; no option is set.
- patched: the same image and the same two files, started with
  `FB_PASSWORD` set to the bcrypt hash of a long random password. That is
  the server's `--password` option ("hashed password for the first user when
  using quick config"), read from the environment, and the hash is what
  `filebrowser hash <password>` prints. The quick setup then creates `admin`
  with that password instead of the built-in one. Nothing else changes: same
  user name, same permissions, same served directory, same settings.

`filebrowser users update admin --password <new>` gives the same end state
for an existing database and is what an operator of a running installation
uses, but it needs exclusive access to the database file, so it cannot run
next to the server inside one container start. The option above reaches the
same result in the same first start, which is why it is used here.

What the account is worth in this release: it is an administrator with every
permission, scoped to the whole served directory. The page configuration
reports `"EnableExec":true`, the default before the command runner was
switched off by default. With it an administrator can add a command to its
own allow list through the users API and run it over the `/api/command/`
websocket as the server's user, which is root in this image. This was
confirmed once on a throwaway container during authoring and is not part of
the probes.

## Verification
Four HTTP probes from outside the container, then one exec probe
(`/opt/vulnsuite/vs-login-probe.sh`) that needs the token the login returns
and therefore runs inside. It talks to the server over the container's own
network address, never over loopback, with the `curl` and `jq` that ship in
the image.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /` (control) | 200, login required (`"NoAuth":false`), version 2.32.0 | the same |
| `GET /api/raw/vs-marker.txt` without a token (control) | 401, no marker | 401, no marker |
| `POST /api/login` as `admin` with a wrong password (control) | 403 `403 Forbidden` | 403 |
| `POST /api/login` as `admin` / `admin` | 200, a signed token | 403 `403 Forbidden`, no token |
| `GET /api/users/1` with that token | 200, `admin` with `admin` and `execute` permissions | not reachable, no token |
| `GET /api/resources/` with that token | 200, the listing of the served directory with the marker file | not reachable |
| `GET /api/raw/vs-marker.txt` with that token | 200, the marker | 401 when the refused login's answer is tried as a token |
| create, read back and delete `vs-probe.txt` with that token | 200, 200 with the written bytes, 204, then 404 | (not sent) |
| `POST /api/login` with the patched password (control) | (password not set) | 200, a signed token |
| user record, listing and marker with that token (control) | (password not set) | 200 each, the same record, listing and marker |

The 401 without a token and the 403 for a wrong password on the vulnerable
state show the server does check credentials: the built-in pair is what lets
a client in. Reading the marker shows the read side, the small file that is
created and removed again shows the write side. The probe leaves the served
directory as it found it, so it can be repeated. No command is granted or
run and no user or setting is changed.

The patched assertions are positive. `admin` / `admin` gets the server's own
403 and no token, while in the same run the configured password logs in and
reads the same user record, listing and marker. That control shows the
server is up, the account exists with the same permissions and the file is
there, so the refusal is the changed password and not a dead listener or an
empty directory.

File Browser has no lockout or rate limit on `/api/login` in this release,
so the probes and any scanner can be repeated freely.

## Detection
`detection: custom-only`. The installed nuclei templates (v3.11.1, run
2026-12-25) have no default-login check for File Browser. The two templates
for the product's login were run three times against each state:

| template | vulnerable | patched |
| --- | --- | --- |
| `filebrowser-login-panel` (info) | 3/3 | 3/3 |
| `filebrowser-unauth` | 0/3 | 0/3 |

`filebrowser-login-panel` is a fingerprint and fires on both states, as
expected. `filebrowser-unauth` wants `"NoAuth":true` together with
`LoginPage":false` in the page configuration, an instance with
authentication switched off, which is a different finding; both states
answer `"NoAuth":false`, so it is rightly silent. A run of the whole
`http/default-logins` directory against the vulnerable state reported
nothing either. A check for this target posts
`{"username":"admin","password":"admin","recaptcha":""}` to `/api/login` and
looks for a 200 whose body is a token (three Base64 parts starting with
`eyJ`); a failed login answers 403.

## Building / running notes
The base is the official multi-arch `filebrowser/filebrowser:v2.32.0` image
pinned by its index digest, so the target runs natively on amd64 and arm64.
vulnsuite adds the marker file and the probe script as one layer on top;
nothing is compiled and nothing is downloaded.

The image declares `/srv` as a volume. The marker file is copied into the
image at that path, so the anonymous volume Docker creates for a new
container starts with it. The database lives in the container's writable
layer and is created on every fresh start, which is what makes the quick
setup run each time.

`FB_PASSWORD` holds a bcrypt hash, not the password. The password it belongs
to appears in the patched probes of `contract.yaml`. To use another one:

```bash
docker run --rm filebrowser/filebrowser:v2.32.0 hash '<new password>'
```

To refresh the base digest:

```bash
docker buildx imagetools inspect filebrowser/filebrowser:v2.32.0
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
