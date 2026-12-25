# consul-script-checks-rce

> Config-axis target: the same official `hashicorp/consul` image and the same
> single-node server in both states. One command-line flag differs:
> `-enable-script-checks` (vulnerable) against `-enable-local-script-checks`
> (patched).

## Design
Not a version bug. A Consul agent can run a command as a health check. Script
checks are off by default; `-enable-script-checks` turns them on for every
check definition, including the ones that arrive over the HTTP API. When that
API is reachable from the network and ACLs are not enabled, registering a
check is running a command on the agent's host. The agent says so itself at
startup:
`using enable-script-checks without ACLs and without allow_write_http_from is DANGEROUS, use enable-local-script-checks instead`.

Both states run
`consul agent -server -bootstrap-expect=1 -bind=127.0.0.1 -client=0.0.0.0`
plus one flag. The cluster traffic (Serf, Raft) stays on loopback; only the
HTTP API on 8500 listens on every interface. No ACL configuration in either
state.

- vulnerable: `-enable-script-checks`.
- patched: `-enable-local-script-checks`, the setting the vendor recommends
  in its advisory. Script checks defined in the agent's own configuration
  files still run; a script check registered over the HTTP API is refused.

What the patched state does and does not cover: it closes the command
execution path and nothing else. The API is still open to anonymous clients,
which can read the catalog and agent configuration and register services and
non-script checks (the control below does exactly that). Closing that takes
ACLs with a default-deny policy, which is the complete fix and what a
production cluster should run; it is left out here so that the two states
differ by the one flag that toggles the flaw.

The image's entrypoint drops to the `consul` user before starting the agent,
as it does in a stock deployment, so the check command runs as `consul`.

## Verification
Four `http` probes from outside, then one `exec` probe (`vs-consul-probe`,
`files/common/vs-consul-probe`) that follows up inside the container:

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /v1/status/leader` (control) | 200, `"127.0.0.1:8300"` | 200, `"127.0.0.1:8300"` |
| `GET /v1/agent/self` | 200, `EnableRemoteScriptChecks: true` | 200, `EnableLocalScriptChecks: true`, `EnableRemoteScriptChecks: false` |
| `PUT /v1/agent/check/register`, a TTL check `vs-ttl` (control) | 200, `X-Consul-Default-Acl-Policy: allow` | 200, `X-Consul-Default-Acl-Policy: allow` |
| `PUT /v1/agent/check/register`, a script check `vs-script` | 200 | 500, `Scripts are disabled on this agent from remote calls; to enable, configure 'enable_script_checks' to true` |
| agent's check list | `vs-script` (type `script`) and `vs-ttl` (type `ttl`) | `vs-ttl` only |
| marker file | appears: `vs-consul-1337 by consul` | does not appear within 8 seconds |
| `PUT /v1/agent/check/deregister/...` | 200 for both | 404 for `vs-script`, 200 for `vs-ttl` |
| after cleanup | no marker, no `vs-` check left | no marker, no `vs-` check left |

The script check's command is
`sh -c 'echo vs-consul-$((7*191)) by $(id -un) > /tmp/vs-consul-marker'` with
a one second interval. The marker content shows that the agent ran it: the
shell evaluated the arithmetic and `id` names the agent's user. The probe
then deregisters both checks, waits for a run that may be in flight, removes
the marker and confirms after three more seconds that it is not written
again, so nothing keeps running.

On patched, the refusal is Consul's own message for a script check that
arrives over the API, and the probe confirms that no such check exists and no
marker appears. The TTL check is the control: the same endpoint accepts a
check that runs nothing, with the same anonymous client, so the refusal is
the script check setting and not a closed or broken API.

## Detection
`custom-only`. `nuclei:hashicorp-consul-rce` exists upstream but does not
detect this target (nuclei v3.11.1, 2026-12-25), three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:hashicorp-consul-rce` as published | 0 / 3 | 0 / 3 |
| the same with the command in `args` | 3 / 3 | 0 / 3 |
| `nuclei:hashicorp-consul-unauth` | 3 / 3 | 3 / 3 |
| `nuclei:hashicorp-consul-agent` (info) | 3 / 3 | 3 / 3 |
| `nuclei:hashicorp-consul-webgui` (panel) | 0 / 3 | 0 / 3 |

The published template registers a service whose check carries the command
in a `script` field and waits for a DNS lookup of an interactsh host. Consul
removed that field long ago in favour of `args`; this agent answers
`Request decode failed: json: unknown field "script"` (400) in both states,
so nothing is registered and nothing runs. A copy that sends
`"args": ["nslookup", "<interactsh host>"]` fires on the vulnerable state
and is silent on the patched one (500, scripts disabled). It needs outbound
DNS from the target, and it leaves its service and check registered.

`hashicorp-consul-unauth` reads `/v1/health/service/consul` and reports the
API being open without ACLs. That is true of both states (see Design), so it
does not tell them apart and is not listed in `detected_by`. The UI is not
enabled, so the panel template has nothing to find.

## Building / running notes
The base is the official multi-arch `hashicorp/consul` image pinned by its
index digest, so the target runs natively on amd64 and arm64. Nothing is
built beyond the overlay layer that adds the probe script.

The release is pinned on purpose. HashiCorp moved Consul from the Mozilla
Public License 2.0 to the Business Source License: 1.17 and later carry the
BSL, and so do the later patch releases of the older lines. 1.16.4 is the
last release of the 1.16 line whose source tree is MPL 2.0 licensed (1.16.5
is the first under the BSL), so do not bump the tag without checking the
`LICENSE` file of the release.

The server needs a few seconds to elect itself leader after the port opens
(`/v1/status/leader` answers 200 with an empty string until then); the seed
step waits for that. Data is kept inside the container, so every start is a
fresh single-node datacenter. To refresh the digest:

```bash
docker buildx imagetools inspect hashicorp/consul:1.16.4
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
