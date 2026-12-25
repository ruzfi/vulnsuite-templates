# apache-flink-unauthenticated-jar-upload

> Config-axis target: one official Apache Flink image in both states, a
> standalone session cluster JobManager whose REST API either accepts jar
> uploads and runs them for any client (the default) or has jar submission
> switched off with `web.submit.enable: false`.

## Design
Not a version bug. Flink has no built-in authentication: the REST API and the
web UI on port 8081 serve every client that can reach them, and by design a
submitted jar is arbitrary code. `src/` builds one image and both states run
it:

- `Dockerfile`: the official multi-arch `flink:2.3.1-java17` image pinned by
  digest, started with the image's own `jobmanager` command. A first stage
  compiles the probe jar with a pinned `eclipse-temurin:17-jdk-jammy`. The
  build adds that jar (`/opt/vs/vs-flink-job.jar`), the probe script, and
  appends `web-options.yaml` to the image's `conf/config.yaml`. Nothing else
  is changed and the JobManager runs as the image's `flink` user.
- `job/VsFlinkJob.java` is the whole source of the probe jar: one class, no
  dependencies, no Flink API.
- `vs-flink-probe` is the verify probe (bash and curl).

The states differ in `web-options.yaml` alone:

| state | `web-options.yaml` | effect |
| --- | --- | --- |
| vulnerable | one comment line, no options | Flink's defaults apply: `web.submit.enable` and `web.cancel.enable` are `true`, so `/jars`, `/jars/upload`, `/jars/{id}/run`, `/jars/{id}/plan` and `DELETE /jars/{id}` are registered and open to everyone. |
| patched | `web.submit.enable: false`, `web.cancel.enable: false` | the jar handlers are not registered: `/jars` and everything under it answer 404, a multipart POST is refused with 400, and the web UI hides "Submit New Job" and the cancel button. |

The patched state is the vendor-documented switch for these endpoints and the
smallest change that removes them. It is not authentication and not a full
fix. The REST API is still open to anonymous clients, and `web.submit.enable`
covers the jar endpoints only: the documentation says that with the flag off,
"session clusters still accept jobs through REST requests (HTTP calls)", which
is the `POST /jobs` endpoint the `flink run` client uses. Likewise
`web.cancel.enable` only affects the UI; jobs can still be cancelled over
REST. A real deployment keeps port 8081 (and the RPC and blob ports) off
untrusted networks with network controls, puts an authenticating reverse
proxy in front of the UI, or turns on mutual TLS for the REST endpoint
(`security.ssl.rest.enabled` with `security.ssl.rest.authentication-enabled`).

## Verification
An `http` probe reads `/config` with no credentials, and an `exec` probe
(`vs-flink-probe`) walks the jar API on `127.0.0.1:8081`, also with no
credentials:

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /config` | 200, version `2.3.1`, `"web-submit":true,"web-cancel":true` | 200, version `2.3.1`, `"web-submit":false,"web-cancel":false` |
| `POST /jars/upload` (multipart part `jarfile`) | 200, stored as `<uuid>_vs-flink-job.jar` | 400 `{"errors":["POST request not allowed"]}` |
| `POST /jars/<id>/run` with `{"programArgsList":["<nonce>"]}` | 400 whose error text carries `vs-flink-job nonce=<nonce> output=[vs-flink-1337 by flink]` | 404 `Not found: /jars/<id>/run` |
| `DELETE /jars/<id>` | 200 | 404 |
| `GET /jars` | 200, the uploaded jar is no longer listed | 404 (also asserted by a separate `http` probe) |
| `GET /jobs/overview` | 200, no jobs | 200, no jobs |
| upload directory on disk | no copy of the jar left | no copy of the jar |

The run request is the impact. Flink loads the uploaded jar and calls its
entry class's `main()` inside the JobManager process to obtain a job graph.
`VsFlinkJob.main()` runs one fixed command,
`sh -c 'echo vs-flink-$((7*191)) by $(id -un)'`, and throws an exception that
carries the command output and the argument it was given. Flink answers 400
(the program produced no job) and returns the exception text, so the response
shows that the shell evaluated the arithmetic (`1337`), that the command ran
as the JobManager's user (`flink`), and, through the random nonce that the
probe generates for each run, that the output comes from this request. The
400 is therefore the expected status of a successful run of this jar, not a
refusal.

The probe is benign: the command is fixed in the jar and only prints, the jar
takes no command from its arguments (the nonce is checked against
`[a-z0-9]{1,32}`), no job is created because `main()` throws before building
one, and the jar is deleted through the API right after the run. Reruns on
the same container pass.

On patched the same requests are refused, and the passing `/config` and
`/jobs/overview` requests show that the refusals come from the missing
handlers and not from a JobManager that failed to start. With no route to
`/jars/upload` the request is rejected before anything is written, which the
last step confirms on disk. On patched the run request uses a made-up jar id,
since no upload can succeed.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:apache-flink-unauth-rce` | 3/3 | 0/3 |

The template posts a few random bytes to `/jars/upload` as `poc.jar` and
looks for `success` and `_poc.jar` in a 200 JSON response. It does not run or
delete what it uploads, so every run leaves one `poc.jar` entry in `GET /jars`
on the vulnerable state until the container is removed; the verify probe is
not affected by those entries. On patched the upload gets the 400 shown
above.

## Building / running notes
Both base images are multi-arch (amd64 and arm64) and the jar is compiled
during the build, so nothing is downloaded besides the two pinned images. Only
the JobManager runs: `main()` of a submitted jar executes in the JobManager,
so no TaskManager is needed to show the impact, and a job that did get
submitted would wait for slots. The service listens on 8081; the RPC and blob
ports are not published. The image's entrypoint rewrites `conf/config.yaml`
at start (it drops comments and adds the RPC address), so the file inside a
running container is not byte-identical to the built one.

To move to another Flink release, change the `flink` tag and digest in
`src/Dockerfile`, the version in the two `/config` probes, and the release in
the documentation links. To refresh the digests:

```bash
docker buildx imagetools inspect flink:2.3.1-java17 --format '{{.Manifest.Digest}}'
docker buildx imagetools inspect eclipse-temurin:17-jdk-jammy --format '{{.Manifest.Digest}}'
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
