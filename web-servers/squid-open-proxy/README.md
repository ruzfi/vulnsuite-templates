# squid-open-proxy

> Config-axis target: one Squid image in front of an internal-only web server;
> the states differ only by the access rule in one `conf.d` file.

## Design
The base is Canonical's `ubuntu/squid` image with its stock `squid.conf`. That
file ends its access list with

```
include /etc/squid/conf.d/*.conf
http_access deny all
```

and the packaged `/etc/squid/conf.d/debian.conf` is the place where the
administrator says who may use the proxy. Both states overlay that one file
and leave everything else alone:

| state | access rule in `conf.d/debian.conf` |
| --- | --- |
| vulnerable | `http_access allow all` |
| patched | `auth_param basic` (the stock `basic_ncsa_auth` helper and `/etc/squid/passwd`), `acl vs_authenticated proxy_auth REQUIRED`, `http_access allow vs_authenticated` |

The patched state also overlays `/etc/squid/passwd` with one fake account.
The rules that come before the include in the stock file (`deny !Safe_ports`,
`deny CONNECT !SSL_ports`, `deny to_localhost`, `deny to_linklocal`) are in
force in both states, so the only thing wrong with the vulnerable state is who
is allowed to use the proxy.

The fix is authentication, not a source address list. The image ships
`http_access allow localnet` in that file, and every client in a container lab
arrives from a private address, so a source ACL would not tell the two states
apart here. Authentication also keeps the proxy usable, which lets the patched
state carry a positive control.

The `intranet` sidecar stands for a service that only the proxy can reach: a
stock `httpd` image with its default page and one extra document,
`/payroll.txt`, that holds a canary string. It has no access control of its
own and publishes no port, so from outside the target's network the only path
to it is a request relayed by Squid.

## Verification
All probes are `http` probes against port 3128 that send the request line in
proxy form (`GET http://intranet/payroll.txt HTTP/1.1`), the way a browser
configured to use the proxy would.

| probe | vulnerable | patched |
| --- | --- | --- |
| no credentials | `200`, the canary line from the sidecar, no `Proxy-Authenticate` header | `407`, `Proxy-Authenticate: Basic realm="vs-proxy"`, no canary |
| `Proxy-Authorization` with the fake account (control, patched only) | | `200`, the canary line |

The patched assertions are positive: the refusal is Squid's own challenge, and
the control shows that the proxy, the helper and the sidecar all work, so a
proxy that failed to start or lost its route to the sidecar cannot pass. The
probes are benign, they read one fixed document and change nothing.

## Detection
`detection: custom-only`. The four open proxy templates in the installed
nuclei-templates were run three times against each state (2026-12-25, nuclei
v3.11.1). Three of them carry the `fuzz` tag, which the default run excludes,
so they were run with `-itags fuzz`.

| template | vulnerable | patched |
| --- | --- | --- |
| `open-proxy-internal` | 0/3 | 0/3 |
| `open-proxy-localhost` | 0/3 | 0/3 |
| `open-proxy-portscan` | 0/3 | 0/3 |
| `open-proxy-external` | 0/3 | 0/3 |

The templates write their requests in proxy form (`GET http://192.168.0.1/`),
but the requests this nuclei version put on the wire were in origin form
(`GET /` with the wanted name in the `Host` header). That reaches a reverse
proxy that routes on `Host`; a forward proxy such as Squid answers it with
`400` and `X-Squid-Error: ERR_INVALID_URL` in both states. Apart from that,
`open-proxy-internal` asks for the name `intranet` and looks for the words
`It works`, which is what the sidecar's default page says, but its request
lines for that name are either malformed (`http:/intranet/`), use `https`, or
go to port 22, which the stock `Safe_ports` rule refuses. `open-proxy-localhost`
and `open-proxy-portscan` ask for services on the proxy's own loopback, which
the stock `to_localhost` rule refuses and which this target does not run.

A working remote check is short: send one proxy-form request for a name that
the scanner cannot reach directly and tell a relayed answer or a Squid gateway
error (the request was accepted) from `407` or `403` (it was refused).

## Building / running notes
The image tag is a channel name, not an exact version: at the pinned digest
`ubuntu/squid:6.6-24.04_edge` is Ubuntu 24.04 with Squid 6.14. Squid has no
page of its own on `/`, so the healthcheck is a TCP check on 3128. The sidecar
is built from `sidecars/intranet` (`FROM httpd` pinned by digest plus the
canary document); Squid resolves its name `intranet` through the container
network's DNS. The account in `files/patched/passwd` is fake
(`vsproxy` / `vs-Proxy-3f9a71`, an apr1 hash). To refresh the digests:

```bash
docker buildx imagetools inspect ubuntu/squid:6.6-24.04_edge
docker buildx imagetools inspect httpd:2.4.66-alpine
```

<!-- No CVE facts, severity, or version boundaries here, see contract.yaml metadata. -->
