# phpmyadmin-unauthenticated-access

> Config-axis target: the same official `phpmyadmin` 5.2.3 image and MariaDB
> sidecar in both states, toggled by whether phpMyAdmin stores the database
> account (`auth_type = 'config'`) or asks for it (`auth_type = 'cookie'`).

## Design
Not a version bug. With `auth_type = 'config'` phpMyAdmin connects with the
`user` and `password` written in its own configuration and never shows a
login form, so the web port itself is the only barrier. The documentation
describes the mode as meant for a single-user machine and tells operators to
protect the directory some other way. An instance published like this hands
every visitor a database session.

- `vulnerable` sets `PMA_USER=root` and `PMA_PASSWORD` to the root password
  of the sidecar. The image's `config.inc.php` turns these two variables
  into `auth_type = 'config'` plus the stored `user` and `password`. This is
  the documented way to get the mode with the official image.
- `patched` leaves both variables out. The same `config.inc.php` then sets
  `auth_type = 'cookie'`, the image default.

Nothing else differs: same image, same `PMA_HOST=db`, same sidecar
(`mariadb:10.11`, database `vsdb`, a long random fake root password that is
in no wordlist), same seeded data. A `seed` step runs
`files/common/vs-seed.php` in the target container with the image's PHP and
`mysqli`. It waits for the sidecar and creates `vsdb.vs_marker` with one row
whose `token` column is `vs-canary-7c2e91b4a6d0`.

This target is separate from the `phpmyadmin-*-cve-*` targets. Those use
cookie authentication in both states and differ by the release; this one
keeps the release and differs by the authentication mode.

## Verification
Two HTTP requests from outside the container and one script inside it.

| probe | vulnerable (`config`) | patched (`cookie`) |
| --- | --- | --- |
| `GET /index.php` | 200, the main page with `logged_in:true`, `auth_type:"config"`, `user:"root"` | 200, the login form (`name="pma_username"`), no `auth_type:"config"` |
| `GET /index.php?route=/sql&db=vsdb&table=vs_marker&pos=0` | 200, the table browser with the marker row | 200, the login form, no marker |
| `vs-pma-probe.php` | see below | see below |

`/opt/vulnsuite/vs-pma-probe.php` runs with the image's PHP CLI and curl
extension against `127.0.0.1`. It loads `/index.php`, reads the CSRF token of
that page and sends
`SELECT token, CURRENT_USER() AS who FROM vs_marker WHERE id = 1` as a POST
to `index.php?route=/sql` (the request the SQL tab makes). When the first
page is the login form it then repeats the query after a login as `root`
with a wrong password and after a login with the real one.

| probe line | vulnerable | patched |
| --- | --- | --- |
| `anonymous` | `200 login_form=no signed_in=yes user=root` | `200 login_form=yes signed_in=no user=-` |
| `anonymous-query` | `200 answer=rows marker=read who=root@%` | `200 answer=login-required marker=absent who=-` |
| `wrong-password` | (not sent) | `login_form=yes signed_in=no user=-` |
| `wrong-password-query` | (not sent) | `200 answer=login-required marker=absent who=-` |
| `login` | (not sent) | `login_form=no signed_in=yes user=root` |
| `credentialed-query` | (not sent) | `200 answer=rows marker=read who=root@%` |

On the vulnerable state a client that has sent no credentials at all gets
the marker value, which is not part of the request, and the server reports
the session's account as `root@%`. `answer=login-required` is phpMyAdmin's
own reply to a query without a session (`{"redirect_flag":"1","success":false}`).
The credentialed control shows that the patched instance is up, reaches the
same database and returns the same row once the account is supplied, so the
refusal is the authentication and not a broken instance or a missing table.

The probes only read. The query is a single `SELECT`; nothing is written,
exported to disk or dropped.

The vulnerable main page is larger than the 256 KiB the HTTP probe reads, so
the vulnerable HTTP probes assert only what must be present; the absence of
the login form on that state is asserted by the script.

## Detection
`detection: custom-only`. Run with nuclei v3.11.1 (nuclei-templates v10.5.4)
against both states, three times each (2026-12-25):

- `nuclei:phpmyadmin-unauth-access` as published is silent on both states
  (0/3 each). It matches the phpMyAdmin 4.x link names (`server_sql.php`,
  `server_status.php`, `server_variables.php`, `server_databases.php`).
  Since 5.0 the same links are routes (`index.php?route=/server/sql` and so
  on), so the template cannot fire on a current release.
- `nuclei:phpmyadmin-misconfiguration` is silent on both states (0/3 each):
  it requests `/phpmyadmin/` and `/phpMyAdmin/` only and matches 4.x
  JavaScript (`opendb_url = 'db_structure.php'`).
- `nuclei:phpmyadmin-panel` (info) reports version 5.2.3 on both states
  (3/3 each), as a panel detection should.
- `nuclei:phpmyadmin-default-login`, `phpmyadmin-setup`, `pma-server-import`
  and `phpmyadmin-fpd` are silent on both states (0/3 each).

The id `phpmyadmin-unauth-access` is listed in `detected_by` for a corrected
local copy that tells the states apart. It keeps the 4.x link names and also
accepts the four 5.x routes (`route=/server/sql`, `route=/server/status`,
`route=/server/variables`, `route=/server/databases`); the cookie, content
type and status matchers are unchanged. Three runs per state: 3/3 on
vulnerable, 0/3 on patched.

## Building / running notes
The base is the official `phpmyadmin:5.2.3` image (Apache and mod_php,
multi-arch) pinned by its index digest; `mariadb:10.11` is multi-arch too.
Nothing is built beyond the overlay layer.

The readiness check requests `/robots.txt`, a static file, so it does not
depend on the database. The seed and the probe each wait for what they need
(the sidecar, a phpMyAdmin page with a token). To refresh the digests:

```bash
docker buildx imagetools inspect phpmyadmin:5.2.3
docker buildx imagetools inspect mariadb:10.11
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
