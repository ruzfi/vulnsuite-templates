# alibaba-canal-admin-default-login

> Config-axis target: the official Canal Admin image with its embedded MySQL
> in both states. The administrator's password is either the one the
> release's own `canal_manager.sql` creates or one set afterwards through the
> console.

## Design
Not a version bug and not a CVE. Canal Admin is the web console (port 8089)
that manages Canal servers, clusters and instances. It keeps its users in the
table `canal_user` of the schema `canal_manager`, and the project's install
script `canal_manager.sql` inserts one row into it: `admin`, role `admin`,
display name `Canal Manager`, with the double SHA-1 of `123456` as password.
The console never asks for a change, so a deployment that followed the quick
start and stopped there accepts `admin` / `123456` from anyone who reaches the
port.

The account controls everything the console manages: the `canal.properties`
of every server and cluster, and the instance configurations, which name the
source databases to replicate from together with the user and password Canal
uses to read their binlogs.

Both states run the official multi-arch `canal/canal-admin:v1.1.8` image,
pinned by digest and unchanged. Its entrypoint starts the MySQL server that is
part of the image, creates the schema `canal_manager` and loads the
`canal_manager.sql` shipped in the image on first start, then starts the
console. No sidecar is involved.

One value is set in both states: `canal.adminPasswd`, the secret Canal servers
present when they fetch their configuration from the console. The project's
Docker instructions pass `admin` for it; the target sets a long random value,
so the well-known console login is the only weak credential and the two states
differ in nothing else.

A `seed` step, run inside the container with the image's own `curl`, logs in
once as `admin` / `123456` and creates one cluster entry (`vs-cluster`) and
one instance configuration (`vs-canary`) that carries a made-up source
database address, user and password. It gives the probes something to read
that only an authenticated administrator can see. No Canal server or ZooKeeper
runs, so the instance is a stored configuration and never starts.

| state | what differs | effect |
| --- | --- | --- |
| vulnerable | nothing; `canal_user` is as the install script left it | `admin` / `123456` logs in |
| patched | the `seed` step ends with the console's change-password request (`PUT /api/v1/user` with the old and a long random new password) | the stored hash changes; `admin` / `123456` is refused |

Why the patched state is a password change and not a newer release: the
vendor never changed this. Every release creates `admin` with `123456` in its
install script. Changing the password in the console (the password entry in
the user menu, which sends the same request as the seed step) is the remedy
and the minimal toggle. Because the change happens after start, the patched
state accepts the default pair for the moment between the console becoming
healthy and the seed step; the verify probes run after it.

What the patched state does not cover: the embedded MySQL keeps the image's
defaults (`canal` / `canal`), which matters only if port 3306 is published;
the target publishes 8089 only. Login tokens are random UUIDs held in the
console's memory, so a restart ends every session.

## Verification
The `http` probes are requests to port 8089 from outside the container. A
login token is random, so the steps that need one (log in, then call the API
with the token in `X-Token`) run as one `exec` probe with `curl` inside the
container against the same listener, and the probe asserts on the full
responses.

| request | vulnerable | patched |
| --- | --- | --- |
| `GET /` (control) | 200, the Canal Admin page | the same |
| `GET /api/v1/canal/instance/1` without a token (control) | `{"code":50014,"message":"Expired token",...}`, no instance content | the same |
| the same with a made-up token (control) | the same refusal | (not sent) |
| `POST /api/v1/user/login` as `admin` with a wrong password (control) | `{"code":50000,...passwd incorrect!...}` | (not sent) |
| `POST /api/v1/user/login` as `admin` / `123456` | `{"code":20000,...}` with a UUID token | `{"code":50000,...passwd incorrect!...}`, no token |
| `GET /api/v1/user/info` with that token | the account: `admin`, role `admin`, `Canal Manager` | (no token to send) |
| `GET /api/v1/canal/clusters` with that token | the seeded cluster | (no token to send) |
| `GET /api/v1/canal/instance/1` with that token | the seeded instance configuration, source database password included | (no token to send) |
| `POST /api/v1/user/login` with the patched password (control) | (password not set) | `{"code":20000,...}` with a UUID token |
| account, cluster list and instance with that token (control) | (password not set) | the same content as on vulnerable |

The console answers HTTP 200 for every outcome and carries the result in the
JSON `code` (20000 success, 50000 error, 50014 missing or unknown token), so
the probes assert on the body.

The vulnerable probes show what the finding means: the well-known pair is the
console's administrator and reads an instance configuration with the
credentials of a source database, which the console refuses to hand out
without a token. Every probe request is a login or a read. Nothing is
created, changed or started by the probes.

The patched assertions are positive: the console's own refusal for
`admin` / `123456`, and in the same run the configured password logging in
and reading the same account, cluster and instance. Those controls show the
console and its database are up, the `admin` account still exists and is
still the administrator and the seeded data is there, so the refusal is the
changed password and not a dead listener or a missing account.

The console has no login lockout, so the probes and scanner runs can be
repeated freely.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:canal-default-login` | 3/3 | 0/3 |

`canal-default-login` posts `{"username":"admin","password":"123456"}` to
`/api/v1/user/login` and wants a 200 with `"code":20000` and
`data":{"token"` in the body. The patched console answers `"code":50000`
without a token. `nuclei:alibaba-canal-info-leak` requests
`/api/v1/canal/config/1/1` without a token and is silent on both states, as it
should be: this release answers that route with the `Expired token` refusal.

## Building / running notes
Nothing is built. The image is about 2.1 GB uncompressed (CentOS 7, a JDK and
MySQL 8.0 in one image) and runs natively on amd64 and arm64. On first start
the entrypoint initialises the MySQL data directory and loads the schema
before it starts the console, so a start takes around a minute; the
healthcheck allows five. The image's start script asks for a 2 to 3 GB heap;
`JAVA_OPTS` is appended after those flags and caps it at 512 MB. With MySQL
the container uses about 650 MB of memory.

To move to another release, change the tag and digest and check the seed
step: it relies on the cluster and instance routes and on the change-password
request asking for `oldPassword`.

To refresh the digest:

```bash
docker buildx imagetools inspect canal/canal-admin:v1.1.8
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
