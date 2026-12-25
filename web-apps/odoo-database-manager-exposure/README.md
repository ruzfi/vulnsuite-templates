# odoo-database-manager-exposure

> Config-axis target: the same official Odoo 17.0 Community image in both
> states, with PostgreSQL 16 as a sidecar and one seeded database. The patched
> state sets `list_db = False` and a long random `admin_passwd` in `odoo.conf`.

## Design
Not a version bug. Odoo ships with the database manager enabled
(`list_db = True`) and no master password. As long as none is set, the master
password is the built-in default `admin`. What the pinned release does in that
state was checked here before writing the probes:

- `POST /web/database/list` returns the database names to anyone, no session
  needed.
- `POST /web/database/backup` with `master_pwd=admin` streams a backup of the
  named database: a `pg_dump` custom-format file, or a zip with `dump.sql`,
  `manifest.json` and the filestore. The same password opens duplicate, drop,
  restore and create.
- `/web/database/manager` renders the manager with a warning that it is not
  protected.

The two states:

- vulnerable: the image as it ships, `odoo.conf` untouched.
- patched: the shipped `odoo.conf` with two lines changed
  (`files/patched/odoo.conf`): `list_db = False`, which turns off the manager
  and every database management call, and `admin_passwd` set to a long random
  value so the default no longer applies. Both are what the Odoo deployment
  guide asks for on an internet-facing system.

Both states run the same seed (`vs-seed.sh`): it creates the database `vsdb`
with the `base` module only and no demo data, gives the application user
`admin` a long random password (so the only weakness is the database manager,
not `admin` / `admin`), and stores one small attachment so the filestore is
not empty.

One behaviour of this release shapes the probes. While the master password is
still the default, the backup, duplicate, drop and restore routes first *set*
the master password to whatever `master_pwd` the request carries, and Odoo
writes the result back to `odoo.conf`. Sending `master_pwd=admin` therefore
keeps the instance exactly as it was (the file then holds a hash of `admin`
and the manager still reports itself unprotected), but sending anything else
would silently set a new master password. The vulnerable probes only ever
send `admin`, and there is deliberately no wrong-password control on that
state.

## Verification
The HTTP probes are sent to port 8069 from outside the container.
`/opt/vulnsuite/vs-probe.py <master password> <admin user password>` runs
inside the Odoo container and prints one line per step.

| request | vulnerable | patched |
| --- | --- | --- |
| `POST /web/database/list` | 200, `"result": ["vsdb"]` | 200, JSON-RPC error `odoo.exceptions.AccessDenied`, no `result`, no database name |
| `POST /web/database/backup`, `master_pwd=admin`, `backup_format=dump` | 200, `Content-Disposition` names `vsdb_<date>.dump`, body starts with `PGDMP` | 200, no `Content-Disposition`, the manager page with `Database backup error: Access Denied` |
| `vs-probe.py admin <admin user password>` | the four lines below | `list: refused`, `backup: refused`, login still accepted |
| `vs-probe.py <patched master password> <admin user password>` (control) | (not sent, see Design) | the same refusals |

An accepted run on the vulnerable state:

```
config: list_db=True master_password_is_admin=True
list: ["vsdb"]
backup: zip archive, attachment=yes, manifest db_name=vsdb version=17.0-20260908, dump.sql res_users=yes, filestore seeded_note=1
login: admin uid=2 is_admin=True
```

and on the patched state:

```
config: list_db=False master_password_is_admin=False
list: refused (odoo.exceptions.AccessDenied)
backup: refused (Access Denied)
login: admin uid=2 is_admin=True
```

The vulnerable probes show the impact: the database name is handed out
without a session, and the default master password returns a real backup.
The dump probe checks the `pg_dump` magic bytes. The script asks for the zip
format, checks the zip magic bytes, opens the archive and confirms that
`manifest.json` names `vsdb`, that `dump.sql` contains the `res_users` table
(where the password hashes live) and that the filestore holds the seeded
attachment. Nothing is written: no database is dropped, duplicated, restored
or created, and the backup is discarded.

The patched assertions are positive. Odoo's own refusals are matched for the
list call and the backup, the `config` line shows that `admin` is no longer
the master password and that listing is off, and the `login` line shows the
application user still signs in to `vsdb` in the same run, so the refusals
come from the configuration and not from a missing database or a dead
PostgreSQL. The control with the patched master password is refused as well,
because `list_db = False` blocks database management regardless of the
password.

## Detection
Run with nuclei v3.11.1 against both states (2026-12-25):

- `nuclei:odoo-unprotected-database` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It wants the "not protected" warning
  on `/web/database/manager`; the patched page says the manager has been
  disabled by the administrator.
- `nuclei:odoo-database-manager` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It matches the per-database action
  buttons, which the disabled manager does not render.
- `nuclei:openerp-database` fires on both states (3/3 and 3/3). It only
  recognises the `/web/database/selector` page, which exists either way, so
  it is not listed in `detected_by`.

A scanner that tests the default master password by calling backup, duplicate
or drop with a value other than `admin` changes the master password of the
vulnerable state (see Design). Restart the target after such a scan.

## Building / running notes
Both images are official and multi-arch (linux/amd64 and linux/arm64), pinned
by their index digests, so the target runs natively on both. Only the two
scripts, and on the patched state `odoo.conf`, are added to the Odoo image.
The seed takes about 15 seconds: installing `base` without demo data and one
`odoo shell` call. Odoo runs as the image's own non-root user on port 8069
and needs no extra capability.

To refresh the digests, run `docker buildx imagetools inspect` on
`odoo:17.0-20260908` and `postgres:16`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
