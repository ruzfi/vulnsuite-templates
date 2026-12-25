# nginx-uri-crlf-injection

> Config-axis target: one nginx image in both states; the states differ only
> by the variable the HTTP to HTTPS redirect is built from.

## Design
Not a version bug. The server is the usual port 80 virtual host that sends
every request to HTTPS:

| state | config | what goes into `Location` |
| --- | --- | --- |
| vulnerable | `location / { return 302 https://$host$uri; }` | `$uri`: the normalised path with percent-encoding decoded, so `%0d%0a` in the request becomes a real CR LF inside the header block |
| patched | `location / { return 302 https://$host$request_uri; }` | `$request_uri`: the request target exactly as the client sent it, still percent-encoded |

nginx writes the value of `return` into the header without escaping, so in the
vulnerable state everything after the decoded CR LF is a header line of the
client's choosing (a cookie, a second `Location`, or, with two CR LF pairs, a
response body). The same applies to `rewrite` and `proxy_set_header` built
from `$uri` or `$document_uri`; the redirect is the most common form and the
one used here. `$uri` also drops the query string, which `$request_uri`
keeps.

There is no content: the server only redirects, so the readiness check expects
the 302 from `/`.

## Verification

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /docs/index.html` (control) | 302, `Location: https://<host>/docs/index.html`, no `X-Vs-Injected` | the same |
| `GET /%0d%0aX-Vs-Injected:%20vs1337` (sent unmodified) | 302, `Location: https://<host>/` followed by a separate response header `X-Vs-Injected: vs1337` | 302, `Location: https://<host>/%0d%0aX-Vs-Injected:%20vs1337`, no `X-Vs-Injected` header |

The probe injects a marker header that no client acts on, not a cookie or a
second redirect. The patched assertion is positive: the redirect is still
issued and its `Location` carries the sequence percent-encoded.

## Detection
`nuclei:crlf-injection-generic` was run three times against each state on
2026-12-25 (nuclei v3.11.1): it fired on the vulnerable state every time (3 of
3, on its first path, `/%0D%0ASet-Cookie:crlfinjection=crlfinjection`) and
stayed silent on the patched one (0 of 3, all 8 requests sent). It injects a
`Set-Cookie` header where the verify probe injects `X-Vs-Injected`.

## Building / running notes
`nginx:1.30.7-alpine` is the official multi-arch image, pinned by its index
digest. Refresh with
`docker buildx imagetools inspect nginx:1.30.7-alpine | grep -m1 Digest`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
