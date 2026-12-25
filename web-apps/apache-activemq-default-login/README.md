# apache-activemq-default-login

> Config-axis target: the same ActiveMQ Classic build in both states, with the
> web console opened to other machines. The states differ in one line of the
> realm file: the `admin` password.

## Design
Not a version bug. The release ships one web console account, `admin` with
the password `admin` and the `admins` group, in `conf/users.properties`
(older releases kept it in `conf/jetty-realm.properties`). The console
(`/admin/`) and the Jolokia JMX API (`/api/jolokia/`) both authenticate
against that file, so whoever knows the pair administers the broker.

The release also keeps the console on loopback, and that is the deployment
precondition of this target: the finding only exists once an operator has
exposed port 8161 without changing the password. `src/Dockerfile` installs
the release tarball and makes two edits that the comments in the shipped
`conf/jetty-spring.properties` name for exposing the console, in both
states:

| file | shipped | this target |
| --- | --- | --- |
| `conf/jetty-spring.properties` | `jetty.http.host=127.0.0.1` | `jetty.http.host=0.0.0.0` |
| `conf/jetty/jetty-security.xml`, client allow-list of the `InetAccessHandler` | `127.0.0.1`, `::1` | `0.0.0.0/0`, `::/0` |

Everything else under `conf/` is the tarball's, including
`jolokia-access.xml` with its loopback-only `allow-origin` list and
`strict-checking`. That list is a CSRF control for browsers and not
authentication: a client that sends `Origin: http://localhost:8161` passes
it from any address, which is what the probes do.

| file | vulnerable (`src/`) | patched (`files/patched/`) |
| --- | --- | --- |
| `users.properties` | byte-identical to the tarball's (`admin=admin`) | the same file with the `admin` line set to a long random password |

The patched state is the plain remediation: the default password is
changed before the console is exposed. The account, its group, the
bind address and the allow-list are the same in both states, so the console
stays reachable and working and only the well-known pair stops opening it.

## Verification
HTTP probes from outside the container, then one exec probe
(`/opt/vs/vs-console-probe.sh`) that talks to the console over the
container's own network address, which Jetty sees as a remote client, never
over loopback.

| request | vulnerable | patched |
| --- | --- | --- |
| realm file against the tarball's copy kept in the image | identical | exactly one line differs, the `admin` line |
| `/admin/queues.jsp`, `/api/jolokia/`, no credentials | 401 with the `ActiveMQRealm` Basic challenge | 401, same challenge |
| `/admin/queues.jsp` as `admin` with a wrong password | 401 | 401 |
| `/admin/queues.jsp` as `admin:admin` | 200, the Queues page with its create form | 401 |
| Jolokia read of `BrokerVersion` as `admin:admin` | 200, the release version | 401 |
| `POST /admin/createDestination.action` for queue `vs.probe` as `admin:admin` | 302, and Jolokia lists the queue | 401, no such queue |
| `GET /admin/deleteDestination.action` for `vs.probe` as `admin:admin` | 302, and the queue is gone | 401 |
| `/admin/queues.jsp` and Jolokia `BrokerVersion` with the patched password (control) | not applicable | 200, the Queues page and the release version |
| Jolokia with the password in the realm file, read by the exec probe (control) | 200 (it is `admin`) | 200, and no `vs.probe` queue |

The 401 without credentials and with a wrong password on the vulnerable
state shows the console is not simply open: the default password is what
lets a client in. Creating a queue is the impact, an administrative change
to the broker made with nothing but the well-known pair. The queue is empty,
holds no message, and is deleted again in the same run, so the target is
left as it started and the probe can be repeated.

The patched assertions are positive. `admin:admin` is refused with 401 on
the console page, on Jolokia and on both console actions, while the same
requests with the patched password answer 200. That control shows the
console and Jolokia are up, reachable from outside and working, so the
refusals come from the changed password and not from a closed port or a
missing application.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:activemq-default-login` fires on the vulnerable state (3/3,
  reporting `admin` / `admin`) and stays silent on the patched one (0/3). It
  requests `/admin/` with `user` / `user` and `admin` / `admin` and wants the
  console's welcome text and the Broker heading in the body.
- `nuclei:activemq-panel` (info) is silent on both states (0/3 each),
  because it expects a console page answered with 200 without credentials
  and this release challenges every path.

## Provenance
Both states run the Apache ActiveMQ Classic release tarball from
`archive.apache.org`, checked against `src/SHA256SUMS`. That file was
computed after checking the tarball against Apache's published `.sha512`
file.

## Building / running notes
The image builds on `linux/amd64` and `linux/arm64` (the Temurin base is
multi-arch and pinned by its index digest). It installs no packages, because
the base already has `curl`. Each `sed` edit in the Dockerfile is followed
by a `grep` for the expected result, so the build fails if upstream's files
change shape. The web console answers 401 on `/` once Jetty is up (it starts
after the broker), which is what the healthcheck waits for. Only 8161 is
published; the broker's other connectors (61616 and so on) run as shipped
but are not used.

The broker itself does not authenticate its messaging clients in the shipped
`activemq.xml` (the JAAS plugin block is commented out). That is a separate
matter from the console login and is the same in both states.

To refresh the base digest:

```bash
docker buildx imagetools inspect eclipse-temurin:17.0.17_10-jre-noble
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
