# frp-dashboard-default-login

> Config-axis target: the same frp 0.36.2 release build in both states. The
> patched state adds two lines to `frps.ini`, `dashboard_user` and
> `dashboard_pwd`.

## Design
Not a version bug. The frp server (frps) serves a web dashboard and a JSON
API when `dashboard_port` is set, both behind HTTP basic authentication.

Where `admin` / `admin` comes from in this release: it is a built-in default,
not only the documented example. `GetDefaultServerConf()` in
`pkg/config/server.go` of 0.36.2 sets `DashboardUser: "admin"` and
`DashboardPwd: "admin"`, so a configuration that enables the dashboard and
says nothing about credentials is protected by that pair. The example file
`conf/frps_full.ini` repeats the same pair (`dashboard_user = admin`,
`dashboard_pwd = admin`), which is how it usually ends up in copied
configurations as well. The built-in values were changed to empty strings in
0.37.0 (pull request 2383); from that release on the pair is only what the
example file shows. This target is pinned to 0.36.2, the last release with
the built-in pair, so the vulnerable state needs no credential lines at all.

- vulnerable: the release's own minimal `frps.ini` plus one line,
  `dashboard_port = 7500`. No `dashboard_user`, no `dashboard_pwd`.
- patched: the same file with `dashboard_user = admin` and a long random
  `dashboard_pwd`. Same binary, same ports, same client.

One container runs frps (7000 for clients, 7500 for the dashboard), a small
internal service on loopback, and one frpc client that registers a single tcp
proxy named `vs-marker-7c3e91ab52d4` with remote port 6000. That gives the
dashboard API something real to disclose. Only 7500 is declared; the client
port and the proxy's remote port stay inside the container.

The dashboard is read-only: it shows the server's version and ports, the
number of clients, and every proxy with its name, type, remote port, domains,
state and traffic. It cannot change tunnels, hence the medium severity.

## Verification
HTTP probes go to the dashboard on 7500 from outside the container.
`src/vs-dashboard-probe.sh` repeats them inside the container against the
container's own network address (not loopback) and prints one line per
request. An exec probe also prints the frps version and the difference
between the release's `frps.ini` and the one in use, so each state shows
exactly which lines it adds. The seed step only waits for the client's proxy
to come up.

| request | vulnerable (no credential lines) | patched (`dashboard_pwd` set) |
| --- | --- | --- |
| `frps --version`, diff against the release `frps.ini` | 0.36.2, `+dashboard_port = 7500` | 0.36.2, plus `dashboard_user` and `dashboard_pwd` |
| `GET /api/proxy/tcp` without credentials (control) | 401, `WWW-Authenticate: Basic realm="Restricted"` | the same |
| `GET /api/proxy/tcp` as `admin` with a wrong password (control) | 401 | (probe script only) 401 |
| `GET /api/proxy/tcp` as `admin` / `admin` | 200, one proxy: the marker, tcp, remote port 6000, online | 401, no marker |
| `GET /api/serverinfo` as `admin` / `admin` | 200, version 0.36.2, bind port 7000, one client, one tcp proxy | 401, no version |
| `GET /api/proxy/tcp` as `admin` with the patched password (control) | (password not set) | 200, the marker proxy, online |

The vulnerable probes show what the finding means: the well-known pair reads
the list of tunnels the server publishes. The no-credentials and
wrong-password controls show the dashboard does check credentials, so the 200
is the default pair and not an open API.

The patched assertions are positive: the server's own 401 for `admin` /
`admin`, and in the same run a 200 with the configured password that returns
the same marker proxy. That control shows the dashboard is up, the client is
connected and the API works, so the refusal is the changed password and not a
dead listener or a missing proxy.

Nothing is written by any probe.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:frp-default-login` fires on the vulnerable state (3/3, on
  `/api/proxy/tcp`) and stays silent on the patched one (0/3). It sends
  `GET /api/proxy/tcp` with basic auth `admin` / `admin` and wants a 200
  whose body holds `"proxies":`; the patched server answers 401.
- `nuclei:unauthenticated-frp` (info) is silent on both states (0/3 each) and
  is not listed in `detected_by`. It wants the dashboard page at `/static/`
  without credentials; this release puts the static files behind the same
  basic authentication, so both states answer 401.

## Building / running notes
`src/Dockerfile` starts from `alpine:3.23` pinned by its index digest and
downloads the official release archive for the build architecture
(`frp_0.36.2_linux_amd64.tar.gz` or `frp_0.36.2_linux_arm64.tar.gz`), checked
against `src/SHA256SUMS`. Nothing is compiled or patched, and no packages are
installed, so the target runs natively on amd64 and arm64. Everything runs as
`nobody`. The release's `frps.ini` is kept as `/opt/frp/frps.ini.dist` for
the diff probe.

The client retries until the server's bind port answers, so the proxy appears
a moment after the dashboard does; the seed step waits for it.

To refresh the pins:

```bash
docker buildx imagetools inspect alpine:3.23
curl -fsSL https://github.com/fatedier/frp/releases/download/v0.36.2/frp_0.36.2_linux_arm64.tar.gz | sha256sum
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
