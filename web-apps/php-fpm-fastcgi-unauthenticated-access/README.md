# php-fpm-fastcgi-unauthenticated-access

> Config-axis target: nginx in front of the official PHP-FPM image, whose
> FastCGI listener on 9000/tcp is reachable from the network in both states.
> One pool directive, `listen.allowed_clients`, toggles the flaw.

## Design
The official `php:8.4.29-fpm-trixie` image (pinned by digest, multi-arch) with
nginx from the Debian 13 package serving `/index.php` through
`fastcgi_pass 127.0.0.1:9000`. Not a version bug: FastCGI has no
authentication, and FPM trusts whatever its client sends, including the
script path and `PHP_VALUE` / `PHP_ADMIN_VALUE` ini overrides. The protocol is
safe only while the web server is the sole client.

| | `fpm-pool.conf` (installed as `php-fpm.d/zz-vs-pool.conf`) |
| --- | --- |
| vulnerable | `listen = 9000` |
| patched | `listen = 9000`, `listen.allowed_clients = 127.0.0.1` |

`listen = 9000` on every address with no `listen.allowed_clients` is what the
official image ships in `zz-docker.conf`, so the vulnerable file restates the
image default and the vulnerable state behaves exactly like the stock image
with its port published. The patched file adds the one directive that limits
FastCGI clients to the web server, which here runs in the same container.
FPM still accepts the TCP connection from any other address but closes it
before reading a request and logs `Connection disallowed`.

Binding the pool to `127.0.0.1:9000` or to a unix socket is an equally valid
hardening. `listen.allowed_clients` was chosen because the port stays open in
both states, so a check has to tell the states apart by FPM's behaviour and
not by whether 9000 is reachable. The directive takes addresses only; a
deployment with the web server in another container lists that container's
address or keeps 9000 on a network only the web server can reach.

The web server is part of the target for two reasons: it is how such a pool
is deployed, and it gives the patched state a positive control (the site is
still served through FastCGI on loopback).

## Verification
Both states run the same four checks; the patched state adds a fifth.

1. `GET /index.php` through nginx returns
   `vs-site-ok sapi=fpm-fcgi include=0 prepend=[]`: the site works and the
   pool's own settings are the PHP defaults (`allow_url_include` off, no
   `auto_prepend_file`).
2. A `net` probe sends one FastCGI responder request straight to 9000/tcp
   from outside the container. It names `/usr/local/lib/php/PEAR.php` (a file
   every PHP image has) as `SCRIPT_FILENAME`, sets
   `PHP_VALUE: auto_prepend_file = php://input` and
   `PHP_ADMIN_VALUE: allow_url_include = On`, and carries a PHP expression as
   its body.
3. `/opt/vs/fcgi_probe.php`, run with `php -n` inside the container, sends
   the same request to the container's routable address and to 127.0.0.1 and
   prints what each returned.

| check | vulnerable | patched |
| --- | --- | --- |
| site through nginx | 200, page served | 200, page served |
| FastCGI from outside | reply carries `X-Powered-By: PHP/8.4.29` and `vs-fcgi:7cd165cad2853d899140eb777210e2f8:fpm-fcgi` | connection accepted, not one byte returned |
| in-container, routable address | `reply=fastcgi end-request=yes eval=7cd1...:fpm-fcgi` | `connect=accepted reply=none` |
| in-container, loopback | `reply=fastcgi end-request=yes eval=7cd1...:fpm-fcgi` | the same: the web server's path is untouched |

The body is `echo "vs-fcgi:" . md5("vs-fpm-" . (7 * 191)) . ":" .
php_sapi_name(); exit;`. The digest is computed by the server and does not
appear in the request, and the `fpm-fcgi` suffix shows it ran in an FPM
worker. It has no side effects: nothing is written, the ini overrides last
for that one request, and `exit` ends it before the named script runs.

The patched loopback result matters: FPM still honours the same overrides
from an allowed client, so the request is refused because of who sent it and
for no other reason. The fifth check reads `php-fpm -tt` and finds
`listen = 9000` together with `listen.allowed_clients = 127.0.0.1`.

The `send` string in the contract is the request as bytes: a begin-request
record, the parameters split over two records so every length byte stays
below 0x80 (the string must survive as UTF-8), and the body as one stdin
record. `fcgi_probe.php` builds the same request from its parts and is the
readable form.

## Detection
`detection` is `custom-only`. The nuclei-templates checkout of 2026-12-25
(nuclei v3.11.1) has no template that speaks FastCGI: nothing under
`network/` or `javascript/` sends a FastCGI record, and the HTTP templates
that mention FPM or FastCGI (`php-fpm-status`, `php-fpm-config`,
`fastcgi-config`, `fastcgi-echo`, `default-fastcgi-page`,
`fastcgi-test-page`) look for a status page, a leaked config file or a test
page over HTTP. Those six against port 80 and all of `network/` and
`javascript/` against port 9000 reported nothing on either state.

A check for this flaw has to send a FastCGI request and read the reply. A
request with no overrides for a script that does not exist is enough to tell
the states apart without running anything: the vulnerable state answers with
a FastCGI stdout record (`Status: 404 Not Found`, `File not found.`), the
patched state closes the connection without a reply.

## Building / running notes
Port 9000 is declared `publish: true` so the `net` probe can reach it when
the target runs with `-expose host`. Through a published port FPM sees the
Docker gateway as the client, which is not 127.0.0.1, so the patched state
drops it like any other remote client.

The build installs `nginx-light` from snapshot.debian.org at the timestamp
the base image was built from (`20261218T000000Z`). To move to a newer PHP
tag, refresh the digest with `docker buildx imagetools inspect php:<tag>` and
set the snapshot timestamp to the one in the new image's
`/etc/apt/sources.list.d/debian.sources`. The first probe expects the
`X-Powered-By` version of the pinned tag.

## Provenance
Built from the official PHP image and the Debian nginx package; no vulhub
image is used. The vulhub `php/fpm` environment is cited as prior art for the
exposed-port scenario; the request and the probe were written from the
FastCGI specification and the FPM configuration manual.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
