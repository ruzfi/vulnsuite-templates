# nps-default-login

> Config-axis target: the same official nps server release in both states.
> The vulnerable state runs the `conf/nps.conf` the release archive ships;
> the patched state changes three values in it: `web_password`, `auth_key`
> and `auth_crypt_key`.

## Design
Not a version bug in the usual sense: it is the configuration the release
ships. The server archive unpacks to a binary, the console's static files
and a `conf/` directory whose `nps.conf` is ready to run. Two things in that
file open the web console (port 8080):

| shipped line | what the server does with it |
| --- | --- |
| `web_username=admin`, `web_password=123` | `POST /login/verify` compares the posted pair with these two settings (`web/controllers/login.go`) and marks the session as administrator when they match. Nothing asks for a change. |
| `#auth_key=test` (commented out) | Every console controller first checks the request for `auth_key` and `timestamp` (`web/controllers/base.go`). If the timestamp is within 20 seconds of the server's clock and `auth_key` equals `md5(<auth_key setting> + timestamp)`, the request is served as administrator without a session. With the setting absent the configured key is the empty string, so the expected value is `md5(timestamp)`, which any client can compute. |

The two are independent: changing only the password leaves the second way in
open, and setting only `auth_key` leaves the first.

A third shipped line matters for the fix. `GET /auth/getauthkey` needs no
session and returns the `auth_key` setting encrypted with AES-CBC under
`auth_crypt_key` (`web/controllers/auth.go`), and the shipped file sets
`auth_crypt_key =1234567812345678`. An `auth_key` set next to that published
value can be fetched, decrypted and used by anyone. This was confirmed once
on a throwaway container during authoring (random `auth_key`, shipped
`auth_crypt_key`: the decrypted key reads the client list without a
session).

- vulnerable: the release's own `nps.conf`, byte for byte
  (`src/nps.conf`).
- patched: the same file with `web_password` set to a long random value,
  `auth_key` uncommented and set to a random value, and `auth_crypt_key` set
  to a different 16-character value (`files/patched/nps.conf`, three changed
  lines). Same binary, same user name, same ports, same stored clients and
  tunnels.

Both states carry the same two small data files in `conf/`, in the format
the server writes itself: one client (`branch-office`, with a verify key)
and one stopped SOCKS5 tunnel on port 9001 that belongs to it. They give the
lists something to return; the tunnel is stored as stopped, so the server
does not open its port.

The shipped file also sets `public_vkey=123`, the bridge password for
clients that bring their own configuration. That is a different entry point
(the bridge port, not the console), it is the same in both states and no
probe touches it.

## Verification
One exec probe that shows the build and the four settings, three HTTP probes
from outside the container, then one exec probe
(`/opt/vs/vs-nps-probe.sh`) for everything that needs a session cookie or
the current time. The script talks to the console over the container's own
network address, never over loopback, and sends only logins and list
requests.

| request | vulnerable | patched |
| --- | --- | --- |
| `nps -version` and the four settings (control) | 0.26.10, `admin` / `123`, `#auth_key=test`, shipped `auth_crypt_key` | 0.26.10, `admin`, the other three changed |
| `POST /client/list` without a session (control) | 302 to `/login/index`, no data | the same |
| `POST /login/verify` as `admin` with a wrong password (control) | 200, `status 0` | 200, `status 0` |
| `POST /login/verify` as `admin` / `123` | 200, `status 1`, `login success` | 200, `status 0`, `username or password incorrect` |
| `/index/index`, `/client/list`, `/index/gettunnel` with that session | 200 each; the client with its verify key, the tunnel | 302 to `/login/index` each |
| `/client/list` and `/index/gettunnel`, no session, `auth_key=md5(timestamp)` with a timestamp one hour old (control) | 302 to `/login/index` | 302 |
| the same with the current timestamp | 200 each; the same client and tunnel | 302 to `/login/index` each |
| `GET /auth/getauthkey`, decrypted with the shipped `auth_crypt_key` | decrypts to an empty key, which reads both lists | does not decrypt |
| login with the configured password, then the three pages (control) | 200 each (the configured password is `123`) | 200 each, the same client and tunnel |
| both lists, no session, `auth_key=md5(<configured key> + timestamp)` (control) | 200 each (the configured key is empty) | 200 each |

The redirect without a session, the refused wrong password and the refused
stale timestamp on the vulnerable state show the console does check all
three: the shipped password and the empty key are what let a client in.

The patched assertions are positive. `admin` / `123` gets the server's own
refusal and its session is redirected, `md5(timestamp)` is redirected, and
the key behind `/auth/getauthkey` no longer decrypts with the shipped value,
while in the same run the configured password and the configured `auth_key`
both read the same client and tunnel. Those controls show the console is up,
the data is there and the web API still works for a caller who knows the
key, so the refusals are the changed settings and not a dead listener or an
empty store.

Nothing is created, changed or deleted, so the probes can be repeated. The
console counts failed logins per source address and refuses further logins
from an address after 10 failures until 60 seconds pass without an attempt;
a successful login clears the count. One verify run makes two failed logins
from the container's address and at most one from the host's, well below
that.

## Detection
`detection: scanner`. Both nps templates of the installed nuclei templates
(nuclei v3.11.1) were run three times against each state on 2026-12-25:

| template | vulnerable | patched |
| --- | --- | --- |
| `nps-default-login` | 3/3 | 0/3 |
| `nps-auth-bypass` | 3/3 | 0/3 |

`nps-default-login` posts `admin` / `123` to `/login/verify` and wants the
`login success` answer. `nps-auth-bypass` posts `auth_key=md5(timestamp)`
with the current timestamp to `/index/gettunnel` and wants a JSON answer
with a tunnel's client in it (`"VerifyKey":`, `Password":`, `Id":`), which
is why the target stores one tunnel: with an empty tunnel list that template
has nothing to match even though the request is accepted. The three failed
logins of the patched runs stay below the console's limit of 10.

## Building / running notes
`src/Dockerfile` starts from a Debian slim image pinned by digest with apt
frozen to a snapshot, downloads the official
`linux_<arch>_server.tar.gz` of the release from GitHub and checks it
against `src/SHA256SUMS` (amd64 and arm64), so the target runs natively on
both. Nothing is compiled. `curl`, `openssl` and `perl` in the image are
only there for the probe script.

`src/nps.conf` is the `conf/nps.conf` of that archive, unchanged; it is kept
in the build context so the patched state can replace it with
`files/patched/nps.conf`. To see that the two differ only in the three
settings:

```bash
diff src/nps.conf files/patched/nps.conf
```

The server runs as an unprivileged user and still listens on the shipped
proxy ports 80 and 443 inside the container; only the console port 8080 is
declared. `runmode = dev` and `log_level=7` are the shipped values too, so
the container log is verbose.

The patched password and key appear in `files/patched/nps.conf`; the
password is also in the patched probes of `contract.yaml`. `auth_crypt_key`
must stay exactly 16 characters long, otherwise `/auth/getauthkey` answers
`status 0`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
