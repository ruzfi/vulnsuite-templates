# nginx-alias-path-traversal

> Config-axis target: one nginx image with the same files in both states; the
> states differ only by one slash in the server config.

## Design
Not a version bug. `alias` replaces the matched location prefix with the alias
path and appends the rest of the request path as is. When the location is
written without a trailing slash and the alias with one, the prefix matches
more than the directory name, and the leftover begins with whatever followed
it:

| state | config | `/static../private/canary.txt` maps to |
| --- | --- | --- |
| vulnerable | `location /static { alias /srv/app/static/; }` | `/srv/app/static/` + `../private/canary.txt`, that is `/srv/app/private/canary.txt` |
| patched | `location /static/ { alias /srv/app/static/; }` | no match for the prefix; the request falls to `location /` and the document root |

`/static..` is a single path segment, so nginx's own `..` normalisation never
sees a parent reference in the request. The escape is exactly one level: a
second `../` in the request is resolved by that normalisation before the
location is chosen, and the request no longer matches (`/static../../etc/passwd`
answered 404 on the vulnerable state, checked by hand on 2026-12-25).

The image holds an application directory with two siblings, the same in both
states:

- `/srv/app/static/site.css`: the published asset (the control).
- `/srv/app/private/canary.txt`: a harmless canary that no location
  publishes.

The document root is the image's stock `/usr/share/nginx/html`. The fix is the
configuration; the canary is still on disk in the patched state.

## Verification

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /static/site.css` (control) | 200, the stylesheet | 200, the stylesheet |
| `GET /static../private/canary.txt` (sent unmodified) | 200, `vs-canary 5b1e7c2a outside the aliased directory` | 404 `404 Not Found`, no `vs-canary` |
| `GET /private/canary.txt` | 404 `404 Not Found` (the canary has no route of its own) | (not probed) |
| `cat /srv/app/private/canary.txt` in the container | (not probed) | the canary, so the 404 above comes from the config and not from a missing file |

The probes only read a canary planted for the purpose. The patched assertions
are positive (nginx's 404 page and the file on disk), so a target that failed
to start cannot pass them.

## Detection
`detection: custom-only`. Three installed nuclei templates touch this class
and each was run three times against each state on 2026-12-25 (nuclei
v3.11.1); none fired on either state (0 of 3 vulnerable, 0 of 3 patched):

- `git-config-nginxoffbyslash` requests `/static../.git/config` (and nine
  other common location names) and matches `[core]`. It does reach the flaw
  here, but it only reports it when a git checkout sits one level above the
  aliased directory. This target has none, so there is nothing for it to
  match.
- `nginx-merge-slashes-path-traversal` tests a different misconfiguration
  (`merge_slashes off`).
- `nginx-api-traversal` looks for the NGINX Plus API behind a traversal, which
  the open source image does not have.

No installed template tests the alias traversal itself, independent of what
lies above the directory.

## Building / running notes
`nginx:1.30.7-alpine` is the official multi-arch image, pinned by its index
digest. Refresh with
`docker buildx imagetools inspect nginx:1.30.7-alpine | grep -m1 Digest`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
