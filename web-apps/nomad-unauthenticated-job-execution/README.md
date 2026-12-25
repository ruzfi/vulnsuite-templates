# nomad-unauthenticated-job-execution

> Config-axis target: the same official `hashicorp/nomad` image and the same
> single-node agent (server and client) in both states. One configuration
> block differs: no `acl` block (vulnerable, the default) against
> `acl { enabled = true }` with a bootstrapped management token (patched).

## Design
Not a version bug. Nomad ships with its ACL system off, and with ACLs off the
HTTP API on port 4646 accepts every request from every client. Submitting a
job is an ordinary API call (`POST /v1/jobs`), and a job tells a client node
what to run. With the `raw_exec` task driver enabled on the client, which
operators do to run host binaries without isolation, a task is a plain child
process of the agent. So reaching the API is running a command on the client
node as the agent's user.

Both states run `nomad agent -config=/etc/nomad.d/agent.hcl` with the same
file: server (`bootstrap_expect = 1`) and client in one agent, `raw_exec`
enabled, RPC and Serf bound to loopback, and only the HTTP API listening on
every interface.

- vulnerable: `files/vulnerable/agent.hcl`, no `acl` block.
- patched: `files/patched/agent.hcl`, the same file plus
  `acl { enabled = true }`. The seed step bootstraps the ACL system with a
  fixed management token (the `X-Nomad-Token` value in `contract.yaml`, a lab
  value with no meaning outside this target). No anonymous policy is created,
  so a request without a token is denied.

`raw_exec` stays enabled in the patched state on purpose, and the control at
the end of the patched probes uses it: the same job runs when it is submitted
with the token. What changed is who may ask, not what the node can do.

The agent runs as `nobody` (`service.user`), not as root. That is what lets
the client start in an ordinary container: as root it tries to create its own
cgroup under a read-only `/sys/fs/cgroup` and exits, while a non-root client
runs without cgroup management and `raw_exec` works as it is. Tasks therefore
run as `nobody`. On a host install the agent usually runs as root, and so do
its `raw_exec` tasks.

## Verification
`http` probes from outside, then an `exec` probe (`vs-nomad-probe`,
`files/common/vs-nomad-probe`) that follows up inside the container against
the agent's non-loopback address. Without an argument the script sends no
token; with one, every request carries it.

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /v1/status/leader` (control) | 200, `"127.0.0.1:4647"` | 200, `"127.0.0.1:4647"` |
| `GET /v1/agent/self`, no token | 200, `ACL.Enabled: false` | 403, `Permission denied` |
| `GET /v1/acl/token/self`, token (control) | not run | 200, `Type: management` |
| `GET /v1/agent/self`, token | not run | 200, `ACL.Enabled: true` |
| `GET /v1/nodes` | 200, `raw_exec` detected and healthy (no token) | the same, with the token |
| `POST /v1/jobs`, batch job `vs-nomad-probe`, no token | 200, an evaluation id | 403, `Permission denied` |
| `vs-nomad-probe`, no token | job 200, allocation `complete`, marker `vs-nomad-1337 by nobody`, purged | job 403, no allocation, no marker, purge and gc refused |
| `vs-nomad-probe`, token | not run | job 404: the anonymous submission registered nothing |
| `POST /v1/jobs`, the same job, token (control) | not run | 200, an evaluation id |
| `vs-nomad-probe`, token | not run | allocation `complete`, marker `vs-nomad-1337 by nobody`, purged |
| after cleanup | job 404, no `vs-` job left | job 404, no `vs-` job left |

The job has one `raw_exec` task whose command is
`/bin/sh -c 'echo vs-nomad-$((7*191)) by $(id -un)'`. The marker is read from
the task's stdout through the allocation logs API
(`/v1/client/fs/logs/<allocation>`). Its content shows that the client ran
the command: the shell evaluated the arithmetic and `id` names the agent's
user. The task writes nothing outside its own allocation directory and exits
at once. The probe then stops and purges the job, runs a garbage collection
so the evaluation and the allocation directory go too, and confirms that the
job answers 404.

On patched, the refusal is Nomad's own answer to a request without a token,
for the read and for the submission alike. The controls show that it is the
ACL system and nothing else: the API answers the management token, the node
still reports `raw_exec` as healthy, and the identical job submitted with the
token runs and produces the same marker.

## Detection
`custom-only`. `nuclei:exposed-nomad` exists upstream but does not tell the
two states apart (nuclei v3.11.1, 2026-12-25), three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:exposed-nomad` as published | 3 / 3 | 3 / 3 |
| the same against `/v1/jobs` instead of `/ui/jobs` | 3 / 3 | 0 / 3 |

The published template requests `/ui/jobs` and matches the words `Nomad` and
`nomad-ui` in an HTML page. That page is the static shell of the web UI. The
agent serves it without a token whether ACLs are enabled or not, and the
jobs are only loaded afterwards through the API, so the match says that a
Nomad UI is there and nothing about access. A copy that requests `/v1/jobs`
and matches a 200 JSON list with an `X-Nomad-Index` header fires on the
vulnerable state and is silent on the patched one (403). It shows that the
API is open to anonymous clients; it does not submit a job, so it does not
show that `raw_exec` is enabled.

## Building / running notes
The base is the official multi-arch `hashicorp/nomad` image pinned by its
index digest, so the target runs natively on amd64 and arm64. Nothing is
built beyond the overlay layer that adds the agent configuration and the
probe script. Nomad is distributed under the Business Source License; this is
the Community binary, and no Enterprise feature or licence is involved.

HashiCorp does not support running Nomad clients in containers, and the
image's entrypoint prints a warning about it
(`NOMAD_SKIP_DOCKER_IMAGE_WARN` silences it and its two second pause). For
this target the limits do not matter: the `docker`, `exec`, `java` and `qemu`
drivers report as unavailable, and `raw_exec`, the only one used, is healthy.

The client needs about ten seconds after the port opens to fingerprint the
node and register it; the seed step waits for the node to be `ready` (and, in
the patched state, bootstraps the ACL system first). Data is kept in
`/tmp/nomad` inside the container, so every start is a fresh single-node
cluster. To refresh the digest:

```bash
docker buildx imagetools inspect hashicorp/nomad:1.9.7
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
