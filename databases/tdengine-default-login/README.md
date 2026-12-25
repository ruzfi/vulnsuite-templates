# tdengine-default-login

> Config-axis target: the same TDengine release image in both states. The
> vulnerable state is the image as shipped; the patched state sets the
> image's `TAOS_ROOT_PASSWORD` variable, which changes the password of `root`
> at first start.

## Design
Not a version bug. A fresh TDengine server creates one account, the
superuser `root`, with the password `taosdata`. The documentation names the
pair and the official image does not ask for another one. The image starts
`taosd` and taosAdapter, the REST front end on 6041, which takes the same
account as HTTP basic auth on `/rest/sql`. This is the open source
(Community) edition; nothing licensed is involved.

- vulnerable: the image as shipped. The vulnerable state is what
  `docker run` of the image gives.
- patched: the same image with `TAOS_ROOT_PASSWORD` set. The image's own
  entrypoint then runs `ALTER USER root PASS '<value>'` once `taosd` is up
  on first start and hands the same value to its bundled taosKeeper. No
  other setting differs.

Both states seed one database, `vsdemo`, with one table, `canary`, holding
one row with the token `vs-canary-4d8a1f6c2b93`. The seed step waits until
`root` can log in with the password of that state (in the patched state:
until the entrypoint has changed it) and then writes the row through the
REST API over loopback.

## Verification
The HTTP probes go to `/rest/sql` on 6041 from outside the container, with
the SQL statement as the request body. taosAdapter answers a failed login
with HTTP 200 and an error code in the JSON body (`"code":855`), so the
probes match on the body, not only on the status. `files/common/vs-native-probe`
runs inside the container and logs in to the native port (6030) with the
image's own `taos` client, once per password given.

| request | vulnerable (`root` / `taosdata`) | patched (password changed) |
| --- | --- | --- |
| `select token from vsdemo.canary` without credentials (control) | 401, `no auth info input`, no canary | the same |
| the same as `root` with a wrong password (control) | `"code":855`, `Authentication failure`, no canary | (not sent) |
| `select server_version()` as `root` / `taosdata` | `"code":0` with `3.3.6.13` | `"code":855`, `Authentication failure` |
| `select ts, token from vsdemo.canary` as `root` / `taosdata` | the canary row | `"code":855`, no canary |
| `select name, super from information_schema.ins_users` as `root` / `taosdata` | `root` with `super` = 1 | (not sent) |
| create database `vsprobe`, create a table, insert one row, read it back, drop the database, as `root` / `taosdata` | `"code":0` each; the row reads back; `vsprobe` is gone afterwards | the create is answered `"code":855`; no `vsprobe` exists |
| `server_version()`, the canary, the user list and `show databases` as `root` with the new password (control) | (not sent) | `"code":0` each, with the canary row |
| `vs-native-probe` on 6030 | `taosdata` reads the canary, a wrong password is refused | `taosdata` is refused, the new password reads the canary |

The vulnerable probes show what the finding means: the well-known pair is
the superuser. It reads a row an anonymous request cannot read, lists the
accounts, and creates, fills and drops a database. The wrong-password
control shows the server does check the password, so the successes are the
default pair and not an open server. The only thing written is the probe
database `vsprobe`, which the same run drops again; the last probe checks
that it is gone and that `vsdemo` is untouched.

The patched assertions are backed by a positive control in the same run: the
same reads succeed with the new password, so the server is up, the canary is
there and the refusals are about the credentials, not a dead port or an
empty database.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:tdengine-default-login` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It first posts `SHOW DATABASES` to
  `/rest/sql` without credentials and wants the 401 `no auth info input`
  answer, then posts it again as `root` / `taosdata` and wants a 200 with
  `"code":0` and a result set. The patched server answers the second request
  with `"code":855`.

## Building / running notes
The base is the official multi-arch image, pinned by its index digest, and
runs natively on amd64 and arm64. Nothing is built beyond the overlay layer.
The image starts `taosd`, taosAdapter, taosKeeper and taosExplorer; only
6041 (REST) and 6030 (native) are declared. Start-up takes a few seconds.
To refresh the digest:

```bash
docker buildx imagetools inspect tdengine/tdengine:3.3.6.13
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
