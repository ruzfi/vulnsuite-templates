# rabbitmq-default-login

> Config-axis target: the same official `rabbitmq` management image in both
> states. The patched state adds one `conf.d` file with one line,
> `loopback_users.guest = true`.

## Design
Not a version bug. Every RabbitMQ node creates a `guest` user with the
password `guest` and the `administrator` tag on first start. RabbitMQ itself
only lets that account connect over loopback (`loopback_users` contains
`guest`), which is what keeps the well-known pair harmless on a fresh
install.

The official Docker image turns that protection off. Checked live on the
pinned image: it ships `/etc/rabbitmq/conf.d/10-defaults.conf` with
`loopback_users.guest = false` under the heading "DEFAULT SETTINGS ARE NOT
MEANT TO BE TAKEN STRAIGHT INTO PRODUCTION", and
`rabbitmqctl environment` shows `{loopback_users,[]}`. So a container started
with no settings accepts `guest` / `guest` from any address on the management
API and on AMQP.

- vulnerable: the image as it ships, no configuration added. The vulnerable
  state is the image default.
- patched: `files/patched/20-vs-loopback-users.conf` is overlaid into
  `/etc/rabbitmq/conf.d/` and sets `loopback_users.guest = true`, which
  overrides the shipped line and gives back the RabbitMQ default
  (`{loopback_users,[<<"guest">>]}`). The account, its password, its tags,
  the listeners and the plugins are untouched, so the only difference is
  where `guest` may log in from.

The production checklist goes further and recommends deleting `guest` and
creating a new administrator with a generated password. The loopback
restriction is used here because it is the smallest change that closes the
finding and it is the behaviour RabbitMQ has without the image's override.

## Verification
HTTP probes go to the management API on 15672 from outside the container.
`files/common/vs-rmq-probe` is an escript run inside the container with the
image's own Erlang: it logs in with `guest` / `guest` to the management API
and to AMQP 0-9-1 on 5672, once over `127.0.0.1` and once over the
container's non-loopback address.

| request | vulnerable (image default) | patched (`loopback_users.guest = true`) |
| --- | --- | --- |
| `GET /api/overview` without credentials (control) | 401, `WWW-Authenticate: Basic realm="RabbitMQ Management"` | the same |
| `GET /api/overview` as `guest` with a wrong password (control) | 401 `Not_Authorized` | (not sent) |
| `GET /api/overview` as `guest` / `guest` | 200, the overview with the version and the cluster name | 401 `User can only log in via localhost` |
| `GET /api/users/guest` as `guest` / `guest` | 200, the user record with the `administrator` tag | 401, same reason |
| `PUT /api/queues/%2F/vs-probe` as `guest` / `guest` | 201 | 401, same reason |
| `GET`, `DELETE`, `GET` on that queue | 200 with the queue, 204, 404 | (see control) |
| probe: management API and AMQP over loopback | 200 with the version, `connection.tune` | the same (control) |
| probe: management API and AMQP over the non-loopback address | 200 with the version, `connection.tune` | 401 `User can only log in via localhost`, `connection.close 403 ACCESS_REFUSED` |
| `rabbitmqctl list_users`, queues named `vs-probe` (control) | (not run) | `guest [administrator]`, 0 |

The vulnerable probes show what the finding means: the well-known pair is an
administrator over the network. The management API returns the node overview
and the user record, and it accepts a write. The write is one empty durable
queue in the default virtual host, deleted again in the same run; no message
is published, no user, permission or policy is changed. On AMQP the probe
stops as soon as the broker answers the login with `connection.tune` and
closes the socket without opening a channel. The wrong-password control shows
the broker does check the password, so the 200 is the default pair and not an
open API.

The patched assertions are positive: RabbitMQ's own refusal for `guest`
arriving from a non-loopback address (`User can only log in via localhost` on
the management API, `ACCESS_REFUSED` on AMQP, where the probe asks for an
explicit close by announcing `authentication_failure_close`), and the same
logins accepted over loopback in the same run. That control shows the broker
is up, the account still exists with the same password and tag, and the
refusal is the loopback rule and not a dead port or a changed password. The
last probe shows the remote `PUT` did not create the queue.

The AMQP login is an `exec` probe because an AMQP frame ends in the byte
0xCE, which a YAML string step cannot carry verbatim.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:rabbitmq-default-login` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It requests `/api/whoami` with
  `guest` / `guest` and looks for `{"name":"guest"` in a JSON 200 answer; the
  patched broker answers 401.
- `nuclei:rabbitmq-amqp-default-login` fires on the vulnerable state (3/3,
  reporting `guest` / `guest`) and stays silent on the patched one (0/3). It
  sends a PLAIN login on AMQP and waits for `connection.tune`. Its port is
  fixed at 5672 in the template, so with `-expose host` the AMQP port has to
  be published on the same number: `-host-port-map 5672=5672`.
- `nuclei:rabbitmq-dashboard` and `nuclei:rabbitmq-detect` (info) fire on
  both states (3/3 each) and are not listed in `detected_by`: the login page
  and the AMQP greeting are there either way, so they only say a RabbitMQ
  node is reachable.

## Building / running notes
The base is the official multi-arch `rabbitmq:4.4.2-management` image pinned
by its index digest, so the target runs natively on amd64 and arm64. Nothing
is built beyond the overlay layer. Port 15672 is the primary port and 5672 is
published as a secondary one. The node takes several seconds to boot before
the management listener answers. To refresh the digest:

```bash
docker buildx imagetools inspect rabbitmq:4.4.2-management
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
