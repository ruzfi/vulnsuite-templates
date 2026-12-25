# phpinfo-page-exposure

> File-axis target: the same official `php:apache` image and site in both
> states, differing only by two diagnostic files in the document root.

## Design
Not a version bug. The site is one `index.php` in `/var/www/html`, the
document root of the official `php:apache` image, served by that image's stock
Apache and mod_php configuration. Nothing in PHP or Apache is patched or
loosened, and no `php.ini` is added.

The application receives its settings as container environment variables, the
usual way for a containerised PHP site: `DB_HOST`, `DB_NAME`, `DB_PASSWORD` and
`PAYMENT_API_KEY`. The last two carry the canaries. The home page uses the
variables but never prints the secrets.

| state | document root | result |
| --- | --- | --- |
| vulnerable | `index.php`, `phpinfo.php`, `info.php` | both diagnostic pages answer anyone with the full `phpinfo()` output |
| patched | `index.php` | the diagnostic pages do not exist; Apache answers 404 |

`phpinfo.php` and `info.php` are the classic one-line `<?php phpinfo();` file
under its two most common names. The fix for this class is removing the file,
which is exactly what the patched state does.

`phpinfo()` prints the process environment twice, in the `Environment` table
and as `$_ENV[...]` entries under `PHP Variables` (the image runs without a
`php.ini`, so `variables_order` keeps its built-in `EGPCS` default), next to
the absolute document root, the server API, the loaded modules and the exact
PHP and Apache versions.

## Verification
All probes are plain unauthenticated `GET` requests and only read.

| request | vulnerable | patched |
| --- | --- | --- |
| `/` | 200, the home page, no canary | 200, the home page, no canary |
| `/phpinfo.php` | 200, the `phpinfo()` page: the title, `Server API` = `Apache 2 Handler`, `DOCUMENT_ROOT` = `/var/www/html`, the `DB_PASSWORD` canary in the `Environment` table and the `PAYMENT_API_KEY` canary as `$_ENV['PAYMENT_API_KEY']` | 404, Apache's own Not Found page, no canary, no `phpinfo()` |
| `/info.php` | 200, the `phpinfo()` page with both canaries in the `Environment` table | 404, Apache's own Not Found page, no canary, no `phpinfo()` |

The home page is the control: it shows the site runs in both states, so the
patched 404 comes from the fix and not from a broken deployment. The patched
assertions are positive (Apache's error page title), so a target that failed
to start cannot pass them. The probes read the secrets, where the scanner
template only looks for the page's fixed headings.

## Detection
`nuclei:phpinfo-files` fired on the vulnerable state and stayed silent on the
patched one, three runs per state (2026-12-25, nuclei v3.11.1). It stops at
the first match, so a run reports either `/phpinfo.php` or `/info.php`.

A wider run with the `phpinfo`, `exposure`, `config` and `php` tags added
nothing that tells the states apart: `php-detect` and two templates that
match on the PHP version in the `X-Powered-By` header reported on both
states, since both run the same image.

## Building / running notes
- The base image is digest-pinned and multi-arch; the overlay build only
  copies the site files, with no download.
- To refresh the pin: `docker buildx imagetools inspect php:<tag>-apache`.
  The `/phpinfo.php` probes assert the PHP version in the page title, so
  update them together with the tag.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
