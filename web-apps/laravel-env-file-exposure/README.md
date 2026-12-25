# laravel-env-file-exposure

> Config-axis target: the same image in both states, differing only by the
> Apache document root and `APP_DEBUG`.

## Design
Not a version bug. The application is the `laravel/laravel` 13.11.0 skeleton
(framework 13.49.0) without its front-end tooling, test suite and
`require-dev` packages, plus one
view for the home page, one route that runs a database query and a `.env`
file. Nothing in the framework is patched or loosened.

The project sits in `/var/www/html`, the document root of the official
`php:apache` image, and Apache keeps that image's stock configuration. The
only additions are `mod_rewrite` (for Laravel's own `public/.htaccess`) and a
virtual host that reads its `DocumentRoot` from `APACHE_DOCUMENT_ROOT`.

| state | environment | result |
| --- | --- | --- |
| vulnerable | `APACHE_DOCUMENT_ROOT=/var/www/html`, `APP_DEBUG=true` | the whole project is served: `/.env`, `/composer.json`, `/storage/logs/laravel.log`; the application answers under `/public/`; exceptions render the debug page |
| patched | `APACHE_DOCUMENT_ROOT=/var/www/html/public`, `APP_DEBUG=false` | only `public/` is served, the application answers at `/`; exceptions render the generic error page |

The vulnerable layout has no root `.htaccess` and no root `index.php`, so `/`
itself answers 403 (the image ships `Options -Indexes`) and the application is
reached at `/public/`. The service healthcheck is a TCP check for that reason.

`.env` carries the canaries: a valid random `APP_KEY`, `DB_DATABASE`,
`DB_PASSWORD` and `MAIL_PASSWORD`. It also says `APP_DEBUG=true`; the
`APP_DEBUG` variable of the container environment wins over the file, which is
how the patched state turns debug off without a second image. No database
runs. `DB_HOST` is `127.0.0.1`, the connection is refused at once, and the
`/orders` route therefore raises a `QueryException` on every request.

## Verification
All probes are plain unauthenticated `GET` requests and only read.

| request | vulnerable | patched |
| --- | --- | --- |
| home page (`/public/` vulnerable, `/` patched) | 200, the home page | 200, the home page |
| `/.env` | 200, the file with `APP_KEY` and the `DB_PASSWORD` and `MAIL_PASSWORD` canaries | 404, Laravel's own Not Found page, no `APP_KEY`, no canary |
| orders page (`/public/orders` vulnerable, `/orders` patched) | 500, the debug exception page: `QueryException`, connection host and port, the `DB_DATABASE` canary, the SQL and the `routes/web.php` frame | 500, the generic Server Error page, none of those |

The home page is the control: it shows the application runs in both states,
so the patched 404 and the generic 500 come from the fix and not from a
broken deployment. The patched assertions are positive (Laravel's error page
titles), so a target that failed to start cannot pass them.

The Laravel 13 exception page shows the exception message, the stack trace
with source excerpts and the request. It does not dump environment variables
as the Whoops page of older releases did, so the debug probe reads the
database name from the exception message, not `APP_KEY` or a password. Those
come from `/.env`.

Each request to the orders page appends the exception to
`storage/logs/laravel.log`, which the vulnerable state also serves.

## Detection
`nuclei:generic-env` fired on the vulnerable state and stayed silent on the
patched one, three runs per state (2026-12-25, nuclei v3.11.1).
`codeigniter-env` behaved the same way, since its matcher accepts any `.env`
with `APP_` or `DB_` keys; it is not listed in `detected_by` because it names
another framework.

`laravel-env`, the template written for this finding, was silent on both
states. It requires `!contains(tolower(content_type), 'text/html')`, and
Apache sends `.env` without a `Content-Type` header (the extension has no MIME
type), so the variable is unset and the expression never holds. With that
condition rewritten as a negative match on the response headers the template
fires on vulnerable and stays silent on patched.

`laravel-debug-error`, `laravel-debug-enabled`, `laravel-debug-infoleak` and
`laravel-log-file` were silent on both states. The first three look for the
Whoops title, the Ignition health check and environment variable names in the
error page, none of which Laravel 13 produces; `laravel-log-file` expects
`local.ERROR` and this application logs as `production.ERROR`.

## Building / running notes
- Both `FROM` lines are digest-pinned and multi-arch. `composer.lock` pins
  every package to an exact version and source commit; the build runs
  `composer install`, which resolves nothing.
- The build downloads the locked packages from GitHub. The install step is
  retried a few times because one timed-out download fails a Composer run.
- `pdo_mysql` is compiled from the PHP source inside the base image, no
  download involved.
- To move to a newer 13.x release, run `composer update` in `src/` with the
  Composer image named in the Dockerfile and commit the new lock.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
