# ecshop-3.6.0-user-referer-sqli-rce

> One build from the ECShop release archive on the official PHP 5.6 Apache
> image, with a MariaDB 10.6 sidecar. The states differ only in
> `ecshop-release.txt` (3.6.0 vulnerable, 4.0.6 patched).

## Design
`src/Dockerfile` downloads the release archive named in `ecshop-release.txt`,
checks its SHA-256 and unpacks its `ecshop/` directory as the web root and
its `appserver/` directory next to it, as the archive lays them out. The
patched state overlays `files/patched/ecshop-release.txt` (4.0.6) into the
build context; nothing else changes. Both PHP MySQL extensions are compiled
in because 3.6.0 uses `mysql` and 4.0.6 uses `mysqli`.

The two releases differ by much more than this fix (4.0.6 is a later feature
release). For the chain the differences are two. In
`includes/lib_insert.php`, `insert_ads()` now starts with
`$arr['num'] = intval($arr['num']); $arr['id'] = intval($arr['id']);`, so
neither argument can carry SQL. In `user.php`, the sign-in page keeps the
Referer in the session instead of printing it as the `back_act` field, so
the header no longer reaches the page output. The marker string of the
template engine is the same in both releases.

4.0.6 is not the first release with the fix. The vendor changed
`insert_ads()` in later builds of 3.6.0 and in 4.0.0 after the flaw became
public, but those archives are not available from a source that can be
pinned; 3.6.0 (build 20170424) and 4.0.6 are the two archives of this line
that the vulhub file mirror keeps.

A seed step (`/opt/vulnsuite/vs-seed.sh`) installs the shop into the `db`
sidecar by posting the steps of ECShop's own web installer
(`install/index.php`: `create_config_file`, `create_database`,
`install_base_data`, `create_admin_passport`, `do_others`, `done`) in the
order the installer page sends them, with the demo catalogue. The
administrator is `admin` with the password in `VS_ADMIN_PASSWORD`. The
installer writes `data/install.lock`, which stops it from running again.

Nothing is enabled for the flaw: the sign-in page is public on every
installation, and the request filter that 3.6.0 loads on every page
(`includes/safety.php`) is active.

## Verification
`/opt/vulnsuite/vs-referer-probe.sh` (sh and curl from the image) requests
`user.php?act=login` three times without signing in and prints one line
each:

| probe output | vulnerable (3.6.0) | patched (4.0.6) |
| --- | --- | --- |
| `login-page` | `200 sign-in-form` | `200 sign-in-form` |
| `union-select` | `200 database-account-returned` | `200 nothing-returned` |
| `template-code` | `200 php-evaluated` | `200 not-evaluated` |

`login-page` is the control that the installed shop serves its sign-in form.
The other two requests add a Referer made of the engine's marker, the text
`ads|`, a serialized array with the `num` and `id` arguments, and the marker
again. `id` ends the quoted position id and opens a `UNION`; `num`, which the
query appends after `LIMIT`, supplies the `SELECT`, whose ninth column is the
ad position template that `insert_ads()` hands to the engine.

For `union-select` that column is `current_user()`:
`database-account-returned` means the `back_act` field of the answer holds
the database account the shop connects with (`ecshop@...`), which no page
prints. For `template-code` the column is the template
`{$vs'];printf('vsrce-%s-%d', php_sapi_name(), 6007*6011);//}`:
`php-evaluated` means the field holds `vsrce-apache2handler-36108077`, the
SAPI name and the product as PHP computed them, neither of which is in the
request. On the patched build the page has no `back_act` field and neither
value appears.

The probe writes nothing: both queries are `SELECT`s and the PHP statement
only prints. It can run any number of times.

## Detection
`detection` is `custom-only`. `nuclei:ecshop-sqli`
(`http/vulnerabilities/other/ecshop-sqli.yaml`) is listed in `detected_by`
for a corrected copy. As published (nuclei v3.11.1, 2026-12-25) both of its
requests use the marker string of ECShop 2.x
(`554fcae493e564ee0dc75bdf2ebf94ca`); 3.x uses a different one
(`45ea207d7a2b68c49582d2d22adf953a`), so the template was silent in 3 of 3
runs against the vulnerable state, and in 3 of 3 against the patched state.

A corrected copy that also sends the template's first request (an
error-based `procedure analyse(extractvalue(...))` in `num`) with the 3.x
marker fired in 3 of 3 runs on vulnerable and was silent in 3 of 3 on
patched. It matches ECShop's "MySQL server error report" page, so it proves
the injection only, and it needs a database server that still has
`PROCEDURE ANALYSE` (MariaDB, MySQL before 8.0).

## Provenance
The flaw and the affected releases are described in the Seebug paper and in
the vulhub environment `ecshop/xianzhi-2017-02-82239600` (MIT, vulhub), both
listed in `metadata.references`. The two release archives are downloaded
from the vulhub file mirror (`file.vulhub.org/download/ecshop/`), the same
files the vulhub base images are built from. No vulhub image, Dockerfile or
payload is used: the image is built as described above, and the probe was
written for this target from ECShop's source.

ECShop is free to download and to use for non-commercial purposes under the
vendor's licence; the archives are fetched at build time and nothing of
ECShop is stored in this repository.

## Building / running notes
The PHP image is multi-arch and ECShop is plain PHP, so both states build
for linux/amd64 and linux/arm64. The build needs no distribution packages,
only the `mysql` and `mysqli` extensions compiled from the PHP source in the
image. The download is retried and the checksum is checked on every attempt.

The shop's interface is Chinese (`zh_cn`, the installer's default). The
`install/` directory is left in place, locked by `data/install.lock`.

To refresh the pins: the base image digest with
`docker buildx imagetools inspect php:5.6-apache`, the sidecar digest with
`docker buildx imagetools inspect mariadb:10.6`, and each archive's SHA-256
from the downloaded file.

<!-- No CVE facts, severity, or version boundaries here; see contract.yaml metadata. -->
