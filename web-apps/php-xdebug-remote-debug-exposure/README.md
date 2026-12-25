# php-xdebug-remote-debug-exposure

> Config-axis target: one PHP + Apache image with Xdebug in both states,
> differing only by `xdebug.ini`.

## Design
The official `php:8.4.29-apache-trixie` image (pinned by digest, multi-arch)
with Xdebug 3.5.3 built from the PECL release tarball (pinned by SHA-256). Not
a version bug: the same extension is safe or exploitable depending purely on
its configuration.

| | `xdebug.ini` |
| --- | --- |
| vulnerable | `xdebug.mode=debug`, `xdebug.discover_client_host=1` |
| patched | `xdebug.mode=off`, `xdebug.discover_client_host=0` |

With client discovery on, Xdebug connects to the address it reads from
`X-Forwarded-For` (then `REMOTE_ADDR`) on port 9003 whenever a request carries
a session trigger; the documentation warns that there is no filter and anybody
who can reach the web server can start a debugging session. Everything else is
the Xdebug default (`start_with_request` is trigger-based in debug mode,
`client_port` 9003).

The patched state is `xdebug.mode=off`, the value the documentation gives for
running with the extension loaded but nothing enabled. Turning discovery off
while leaving `mode=debug` would still be a step debugger on a served site
(it dials `xdebug.client_host`), so `off` is the hardened choice here.
`ini_get("xdebug.mode")` reads back empty in that state because PHP's ini
parser turns a bare `off` into an empty string; `xdebug_info("mode")` is the
reliable view.

Xdebug 2 spells the same misconfiguration `xdebug.remote_enable=1` +
`xdebug.remote_connect_back=1` on port 9000. This target covers the Xdebug 3
form on a supported PHP.

## Verification
`/opt/vs/dbgp_probe.php` is a small DBGp client run inside the container with
`php -n` (no ini, so the probe process itself never loads Xdebug). It listens
on the container's non-loopback address only, requests the page from Apache on
127.0.0.1 and names its own address in `X-Forwarded-For`, so a connection can
only arrive through client discovery, not through the `client_host=localhost`
fallback. It then prints what it saw:

| step | vulnerable | patched |
| --- | --- | --- |
| control: `GET /index.php` (no trigger) | 200, page served, no connect-back, no cookie | same |
| trigger: `GET /index.php?XDEBUG_SESSION_START=vsprobe` | Apache connects back within 5 s; the DBGp `init` packet names engine 3.5.3 and `file:///var/www/html/index.php`; `eval` of `md5("vs-xdebug-" . (7 * 191)) . ":" . php_sapi_name()` returns `d3da7eadf0391e78d48bbc571f1e8cb8:apache2handler`; after `detach` the page completes with 200 and `Set-Cookie: XDEBUG_SESSION` | no connect-back within 5 s; 200, page served, no cookie |

The `apache2handler` suffix shows the expression ran in the Apache worker and
not in the probe's own CLI process. The expression has no side effects and the
session is detached, so the paused request finishes normally.

The patched state adds an `exec` probe that reads `xdebug=3.5.3 modes=[]`:
the same extension is still loaded, with no feature enabled. A plain HTTP probe
in both states confirms the page itself is identical.

## Detection
`nuclei:CVE-2015-10141` fired 3 of 3 on the vulnerable state and stayed silent
3 of 3 on the patched one (2026-12-25). The template sends
`XDEBUG_SESSION_START` with an interactsh hostname in `X-Forwarded-For` and
matches the DNS lookup plus the `XDEBUG_SESSION` cookie, so it needs the target
to have outbound DNS. Its title names Xdebug 2; the check is behavioural and
fires on Xdebug 3 with client discovery as well. `nuclei:wamp-xdebug-detect`
does not apply (it reads a WAMP phpinfo page for the Xdebug 2 setting).

## Provenance
Built from the official PHP image and the upstream Xdebug release; no vulhub
image is used. The vulhub `php/xdebug-rce` environment is cited as prior art
for the configuration pair; the probe was written from the Xdebug and DBGp
documentation.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
