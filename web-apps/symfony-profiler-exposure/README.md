# symfony-profiler-exposure

> Config-axis target: the same image in both states, differing only by
> `APP_ENV` and `APP_DEBUG`.

## Design
Not a version bug. The application is the `symfony/skeleton` 7.4 project with
`symfony/web-profiler-bundle` installed the documented way (`require-dev`),
one controller for the home page and one parameter in `config/services.yaml`.
Nothing in the profiler is patched or loosened.

The image carries the dev dependencies in both states, as a host deployed
with a plain `composer install` does. Whether the profiler exists is decided
at run time by the skeleton's own files: `config/bundles.php` registers
`WebProfilerBundle` for `dev` and `test` only, and
`config/routes/web_profiler.yaml` imports the `/_profiler` and `/_wdt` routes
under `when@dev`.

| state | environment | result |
| --- | --- | --- |
| vulnerable | `APP_ENV=dev`, `APP_DEBUG=1` | profiler bundle and routes registered, every request recorded |
| patched | `APP_ENV=prod`, `APP_DEBUG=0` | bundle not registered, no `/_profiler` route, nothing recorded |

Three canary values make the disclosure concrete. `APP_SECRET` and
`DATABASE_URL` are set in the container environment in both states (no
database is involved, the variable only stands for a deployment secret), and
`app.partner_api_token` is a parameter in `config/services.yaml`.

## Verification
All probes are plain unauthenticated `GET` requests and only read.

| request | vulnerable | patched |
| --- | --- | --- |
| `/` | 200, the home page | 200, the home page, no `X-Debug-Token` or `X-Debug-Token-Link` header |
| `/_profiler/` | 302 to the profiler's search results | 404, Symfony's production error page |
| `/_profiler/latest?panel=request` | 200, the Server Parameters table of the last recorded request with the `APP_SECRET` and `DATABASE_URL` canaries | 404, no canary |
| `/_profiler/phpinfo` | 200, `phpinfo()` with the `DATABASE_URL` canary in `$_SERVER` | 404, no canary, no `phpinfo()` |
| `/_profiler/open?file=config/services.yaml&line=10` | 200, the file's source with the `app.partner_api_token` canary | 404, no canary |

The home page is the control: it answers the same way in both states, so a
patched 404 comes from the missing route and not from a broken application.
Every patched assertion is positive (the production error page body), so a
target that failed to start cannot pass it.

`/_profiler/latest` needs at least one recorded request. The healthcheck and
the home page probe both produce one before it runs; requests to the profiler
itself are not recorded.

`/_profiler/open` refuses any path with a component that starts with a dot,
so `.env` cannot be read through it (404 in both states). The probe reads a
configuration file instead.

## Detection
`nuclei:symfony-profiler`, `nuclei:symfony-debug` and `nuclei:phpinfo-files`
each fired on the vulnerable state and stayed silent on the patched one, three
runs per state (2026-12-25, nuclei v3.11.1).

`symfony-profiler` matches the profiler's search results page,
`symfony-debug` matches the `X-Debug-Token-Link` response header on the home
page, and `phpinfo-files` matches `/_profiler/phpinfo`.

The other Symfony templates in the same checkout (`symfony-fragment`,
`symfony-rce`, `symfony-fosjrouting-bundle`, `symfony-conflicting-misconfig`,
`symfony-security-config`, `symfony-database-config`, `symfony-security`,
`default-symfony-page`) are silent on both states: they look for other
findings that this application does not have.

## Building / running notes
- Both `FROM` lines are digest-pinned and multi-arch. `composer.lock` pins
  every package to an exact version and source commit; the build runs
  `composer install`, which resolves nothing.
- The build downloads the locked packages from GitHub. The install step is
  retried a few times because one timed-out download fails a Composer run.
- To move to a newer 7.4 patch release, run `composer update` in `src/` with
  the Composer image named in the Dockerfile and commit the new lock. The
  phpinfo probe names the PHP version of the base image, so update it together
  with the `php` digest.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
