# php-8.1.0-dev-zerodium-backdoor

> php-src built from source at one commit of the development branch and
> served by the CLI built-in web server. The two states are two consecutive
> upstream commits: the one that added the code and the one that reverted it.

## Design
`src/Dockerfile` builds PHP from the GitHub source archive of a single
php-src commit. `SOURCE` holds one `sha256sum` line,
`<sha256>  <commit>.tar.gz`; the build downloads that archive, checks it
against the line and records the commit in `/usr/local/share/php-src-commit`.

| state | `SOURCE` | commit | `ext/zlib/zlib.c` |
| --- | --- | --- | --- |
| vulnerable | `src/SOURCE` | `c730aa26` ("[skip-ci] Fix typo") | carries the added block |
| patched | `files/patched/SOURCE` | `046827a7` (upstream's revert, the direct child) | block removed |

The patched state overlays `SOURCE` and nothing else. The two trees differ in
the eleven lines the first commit added to
`php_zlib_output_compression_start()`, so the images differ in that function
and in the recorded commit id.

The same block was pushed a second time later that day (`2b0f239b`) and
reverted again (`8d743d52`). That second pair has the same content as the
first; this target uses the first pair.

How the added code is reached, and why no special configuration is needed:

- `php_zlib_output_compression_start()` is called from the zlib extension's
  request startup on every request, before the script runs and whether or not
  `zlib.output_compression` is on (it is off here, the default; the page
  prints the setting). The only build precondition is that the zlib
  extension is compiled in.
- The block looks up `HTTP_USER_AGENTT` in `$_SERVER`, which is how PHP
  exposes a request header named `User-Agentt` (double `t`). If the value
  contains `zerodium` anywhere (`strstr`), the value from its ninth byte on
  is passed to `zend_eval_string()`. With `zerodium` as the first eight
  characters, that is everything after the word.
- The evaluated code runs inside the server process before the script, so
  what it prints comes first in the response body.

PHP is configured with `--disable-all --disable-cgi --disable-phpdbg
--with-zlib`: the CLI SAPI with the core, the always-on extensions and zlib.
No `php.ini` is installed, so every setting is the built-in default. The
server is `php -S 0.0.0.0:8080 -t /var/www/html` running as `www-data`, and
`index.php` prints a fixed line, the version, the SAPI and the zlib status.
It does not read or reflect any request header.

## Verification
One `exec` probe and four `http` probes per state, all `GET /index.php`:

| probe | vulnerable | patched |
| --- | --- | --- |
| `cat /usr/local/share/php-src-commit` | `c730aa26...` | `046827a7...` |
| no extra header (control) | 200, normal page, `X-Powered-By: PHP/8.1.0-dev`, zlib loaded, no marker | the same |
| payload in `User-Agent` (one `t`) | 200, normal page, no marker | the same |
| `User-Agentt` with the PHP statement but without the `zerodium` prefix | 200, normal page, no marker | the same |
| `User-Agentt: zerodium<statement>` | 200, body starts with `vsbd-1337-cli-server-4.1.0-dev`, then the normal page | 200, normal page, no marker |

The statement is
`echo 'vsbd-'.(7*191).'-'.PHP_SAPI.'-'.zend_version()."\n";`. The marker
`vsbd-1337-cli-server-4.1.0-dev` does not occur in the request: the product
is computed, and the SAPI name and the engine version come from the server
process. So the body shows that the header value was evaluated as PHP in the
web server, not echoed. The two negative probes show that the trigger is
exactly the misspelt header plus the keyword, and that the page itself never
reflects a header. On patched the same request returns only the normal page.
Both states report the same PHP version, so the difference is the commit and
not a version change.

The probes are benign: one `echo` of a computed string, no command, no file
access, nothing written on the server.

## Detection
`detection: scanner`. nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:php-zerodium-backdoor-rce` | 3/3 | 0/3 |

The template sends `User-Agentt: zerodiumvar_dump(233333*333332);` to the
base URL and matches `int(77777355556)` in the body. `/` is served by
`index.php`, so the base URL is enough.

## Provenance
The vulhub environment `php/8.1-backdoor` (MIT, vulhub) documents the same
flaw and is listed in `metadata.references`. No vulhub image, Dockerfile or
payload is used: its image is amd64 only, while this target builds the
upstream commits from source for amd64 and arm64, and the probe was written
from the upstream diff.

## Building / running notes
Multi-arch: `debian:bullseye-20240612-slim` is pinned by its manifest-list
digest and the build is plain C. The toolchain (gcc, autoconf, bison, re2c,
zlib headers) comes from `snapshot.debian.org` at a fixed timestamp; the
runtime stage installs no package (zlib is already in the base image). Each
state downloads a source archive of about 15 MB and builds in a few
minutes; the image is about 160 MB uncompressed.

The archives are GitHub's generated `archive/<commit>.tar.gz` files. If
GitHub ever changes how it generates them the checksums in the two `SOURCE`
files need refreshing:

```bash
curl -fsSL https://github.com/php/php-src/archive/<commit>.tar.gz | sha256sum
docker buildx imagetools inspect debian:bullseye-20240612-slim
```

The built-in server handles one request at a time, which is enough for a
scan target.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
