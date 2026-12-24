# etcd-unauthenticated-access

> Config-axis target: the same official `etcd` image and the same command line
> in both states. The patched state differs only by a startup seed step that
> creates a `root` user and runs `etcdctl auth enable`.

## Design
Not a version bug. etcd ships with authentication disabled, and its own
default keeps the client API on loopback; a server becomes exposed when an
operator points `--listen-client-urls` at every interface (which every
clustered or containerised deployment has to do) and never turns
authentication on. Both states start
`etcd --data-dir /var/lib/etcd --listen-client-urls http://0.0.0.0:2379 --advertise-client-urls http://0.0.0.0:2379`
and seed one canary key, `/vsdemo/canary`, with the image's own `etcdctl`, so
there is real data to read.

- vulnerable: nothing else. Every v3 RPC is open to any client, over gRPC and
  over the HTTP gRPC gateway on the same port.
- patched: the seed step goes on to run `etcdctl role add root`,
  `etcdctl user add root:<password>`, `etcdctl user grant-role root root` and
  `etcdctl auth enable`. The listen address, the port, the data and the
  server flags are the same, so the only difference is that a client has to
  authenticate first. No other user or role exists, so an anonymous client has
  no permission on any key. The password is a long random string that is not
  in any scanner wordlist.

Authentication is switched on through the API and not through a flag because
etcd has no flag or config key for it: `auth enable` is the only way, and it
is stored in the data directory.

## Verification
The anonymous requests are HTTP probes against the gRPC gateway on 2379, the
path a remote client takes. Keys and values are base64 in that API.

| request | vulnerable (auth disabled) | patched (auth enabled) |
| --- | --- | --- |
| `POST /v3/kv/range` for `/vsdemo/canary` | 200, the canary value | 400, `etcdserver: user name is empty`, no value |
| `POST /v3/kv/put` of `/vsdemo/vsprobe` = `1337` | 200, a new revision | 400, `etcdserver: user name is empty` |
| `POST /v3/kv/range` for `/vsdemo/vsprobe` | 200, `1337` | (not sent) |
| `POST /v3/kv/deleterange` for `/vsdemo/vsprobe` | 200, `"deleted":"1"` | 400, `etcdserver: user name is empty` |
| `POST /v3/auth/authenticate` as `root` with a wrong password | 400, `etcdserver: authentication is not enabled` | 400, `etcdserver: authentication failed, invalid user ID or password` |
| `POST /v3/auth/authenticate` as `root` with the password (control) | (not sent) | 200, a token |
| `etcdctl --user root:<password> get /vsdemo/canary` (control) | (not sent) | the canary value |
| `etcdctl --user root:<password> get --count-only /vsdemo/vsprobe` (control) | (not sent) | count 0 |

The vulnerable probes show what the finding means: stored data can be read,
written and deleted with no credentials. The write is one probe key, removed
again by the same run; the seeded canary is only read. The
`authentication is not enabled` answer is the server stating its own
configuration.

The patched assertions are positive: etcd's own `user name is empty` error
(gRPC `InvalidArgument`, which the gateway maps to HTTP 400, not 401) for each
anonymous request, a wrong password refused, and then the right password
accepted and the same canary read back with it. That control shows the server
is up, holds the same data and is fully working, so the refusal is
authentication and not a dead or filtered port. The count of 0 shows the
anonymous put did not land. The `etcdctl` control is an exec probe because an
authenticated gateway request needs the token from the previous response,
which a single HTTP probe cannot carry; it connects to the container's
non-loopback address.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:http-etcd-unauthenticated-api-v3` fires on the vulnerable state
  (3/3) and stays silent on the patched one (0/3). It posts `{}` to
  `/v3/auth/status` and looks for `authRevision` without `"enabled":true`;
  this server version refuses that call for an anonymous client once
  authentication is on (400, `user name is empty`).
- `nuclei:etcd-version` (info) fires on both states (3/3 each) and is not
  listed in `detected_by`: `/version` is answered before authentication, so
  it only says an etcd server is there.
- `nuclei:http-etcd-unauthenticated-api-data-leak`,
  `nuclei:http-etcd-unauthenticated-raft` and `nuclei:unauth-etcd-server` are
  silent on both states (0/3 each): they request the v2 API (`/v2/auth/roles`,
  `/members`, `/v2/keys/`), which this server version does not serve by
  default (404). `nuclei:kubernetes-etcd-keys` looks for leaked key files on a
  web server and does not apply.

## Building / running notes
The base is the official multi-arch `quay.io/coreos/etcd` image pinned by its
index digest (the same pin the apisix targets use for their sidecar), so the
target runs natively on amd64 and arm64. Nothing is built. The data directory
is inside the container, so every start is a fresh single-member cluster and
the seed step runs again. To refresh the digest:

```bash
docker buildx imagetools inspect quay.io/coreos/etcd:v3.5.4
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
