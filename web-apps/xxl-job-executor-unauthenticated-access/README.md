# xxl-job-executor-unauthenticated-access

> Config-axis target: one XXL-JOB executor image in both states, built from
> the upstream release source. The executor's `xxl.job.accessToken` is either
> empty (the shipped default) or set.

## Design
Not a version bug and not a CVE. An XXL-JOB deployment has two parts: the
admin (scheduling center) and the executors that run the jobs. Since 2.2.0
the executor embeds a small HTTP server (port 9999) with a JSON API that the
admin calls: `/beat`, `/idleBeat`, `/run`, `/kill`, `/log`. `/run` accepts a
complete job definition, including "GLUE" jobs whose source travels in the
request (`GLUE_SHELL`, `GLUE_GROOVY`, Python, PHP, Node.js, PowerShell), and
the executor writes that source to a file and runs it. The only protection is
an optional shared secret: the request handler compares the
`XXL-JOB-ACCESS-TOKEN` header with `xxl.job.accessToken`, and skips the check
when the setting is empty. The sample executor's `application.properties`
ships `xxl.job.accessToken=` (empty), so whoever reaches port 9999 can run
commands as the executor's user.

`src/` builds one image, used by both states:

- `Dockerfile`, build stage: the multi-arch `maven:3.9.9-eclipse-temurin-8`
  image pinned by digest downloads the release source archive named in
  `xxl-job-release`, checks its SHA-256 and the commit id recorded in the
  archive, and builds `xxl-job-executor-sample-springboot` (with
  `xxl-job-core`) with `mvn --strict-checksums`. Nothing in the source is
  changed.
- `Dockerfile`, runtime stage: the multi-arch `eclipse-temurin:8u442-b06-jre`
  image pinned by digest (upstream's own Dockerfile uses `openjdk:8-jre-slim`,
  an image line that is deprecated), the jar, the probe, and `iputils-ping` from a
  dated `snapshot.ubuntu.com` archive (see Detection). The start command is
  upstream's, `java $JAVA_OPTS -jar /app.jar $PARAMS`. The executor runs as
  the unprivileged user `xxl`; upstream's image runs it as root.
- `vs-xxl-probe` is the verify probe (sh and curl).

The states differ in one setting, passed through upstream's `PARAMS`
variable:

| state | `PARAMS` | effect |
| --- | --- | --- |
| vulnerable | empty | `xxl.job.accessToken` is empty as shipped; the API serves every client |
| patched | `--xxl.job.accessToken=vs-executor-token-7c41d9` | a request without that value in `XXL-JOB-ACCESS-TOKEN` is answered `{"code":500,"msg":"The access token is wrong."}` before any handler runs |

Why the patched state is a setting and not a newer release: the vendor never
changed this code path. The token check in `EmbedServer` is the same in every
later 2.x and 3.0 release, still skipped for an empty token. What changed is
the surroundings: 2.3.0 logs a warning at startup when the token is empty,
and from 2.3.1 on the sample configurations ship
`xxl.job.accessToken=default_token` with the advice to choose your own value
in production. A later release in its shipped configuration would therefore
be "patched" only by a token that every scanner knows (the public nuclei
template sends exactly that value), and it would differ from 2.2.0 in many
unrelated ways. Setting a private token on the same build is the documented
hardening and the minimal toggle.

What the patched state does not cover: the token is a single static secret
sent in clear text over HTTP, shared by the admin and all executors. It stops
anonymous clients; a production deployment should also keep port 9999
reachable from the admin only.

Only the executor runs. The admin and its MySQL database are not part of the
target: the executor starts and serves its API without them and retries its
registration with `http://127.0.0.1:8080/xxl-job-admin` (the sample's
default address) every 30 seconds in the background. The sample's own web
port 8081 (a one-line index page) is not published.

## Verification
`http` probes from outside, then the `exec` probe `vs-xxl-probe` inside the
container, talking to the API on the container's non-loopback address:

| step | vulnerable | patched, no token | patched, with the token (control) |
| --- | --- | --- | --- |
| `POST /beat` | `{"code":200}` | `{"code":500,"msg":"The access token is wrong."}` | `{"code":200}` |
| `POST /run`, a `GLUE_SHELL` job (job id 71337) | `{"code":200}` | `{"code":500,"msg":"The access token is wrong."}` | `{"code":200}` |
| marker file | appears: `vs-xxl-job-1337 by xxl` | does not appear within 5 seconds | appears: `vs-xxl-job-1337 by xxl` |
| job script under the executor's log path | stored | none | stored |
| `POST /kill` for the job | `{"code":200}` | `{"code":500,"msg":"The access token is wrong."}` | `{"code":200}` |
| after cleanup | 0 files left | 0 files left | 0 files left |

The API answers every request with HTTP status 200 and carries the result in
the JSON `code`, so the probes assert on the body.

The job's script is
`echo vs-xxl-job-$((7*191)) by $(id -un) > /tmp/vs-xxl-job-marker`. The
marker content shows that the executor ran it through bash: the arithmetic
was evaluated and `id` names the executor's user. On the vulnerable state the
job is sent by the anonymous `http` probe from outside and the `exec` probe
only follows up; in the control the `exec` probe sends the same job itself
with the token. In every case the probe then asks the executor to drop the
job's thread and removes the marker, the stored script, the job's log file
and the pending result callback (the executor keeps a job's result in a file
and retries delivering it to the admin, which is not there).

On patched, the anonymous requests are refused with the executor's own token
error, no script is stored and no marker appears. The control proves that the
same executor still runs the same job for a client that knows the token, so
the refusals come from the token check and not from a broken executor.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:xxljob-executor-unauth` | 3/3 | 0/3 |
| `nuclei:xxljob-panel` (panel) | 0/3 | 0/3 |
| `nuclei:xxljob-default-login` | 0/3 | 0/3 |

`xxljob-executor-unauth` posts a `GLUE_SHELL` job to `/run` whose script is
`ping <interactsh host>`, with the header `Xxl-Job-Access-Token: default_token`,
and wants `{"code":200}` plus a DNS lookup of that host. Three things follow:

- It needs `ping` in the executor's environment and outbound DNS from the
  target. The JRE base image has no `ping`, which any ordinary host has, so
  the image adds `iputils-ping`; without it the job is accepted but nothing
  is looked up and the template stays silent. Nothing else was adapted to the
  template.
- The script has no `-c`, so every run of the template leaves one `ping`
  process (and its job thread) running in the container until it is stopped.
- Because it sends `default_token`, it also fires on an executor that uses
  the token later releases ship by default. The patched state uses a
  different token and answers `The access token is wrong.`

`xxljob-panel` and `xxljob-default-login` look for the admin web console
under `/xxl-job-admin`, and `nuclei:CVE-2020-23814` is an authenticated
stored XSS in that console; the admin is not part of this target, so they
have nothing to find (CVE-2020-23814 needs admin credentials and was not
run).

## Provenance
The flaw and the request shape are described in the vulhub environment
`xxl-job/unacc` (MIT, vulhub), which is listed in `metadata.references`. No
vulhub image, Dockerfile or payload is used: the image is built from the
upstream release source as described above and the probe was written for
this target.

## Building / running notes
The first build downloads the source archive from GitHub and the Maven
dependencies from Maven Central (a few minutes); the image is about 410 MB
uncompressed. To move to another release, update the three values in
`src/xxl-job-release` (the commit id is the one the tag points to) and check
that the sample still reads `xxl.job.accessToken`: from 2.5.0 the setting is
named `xxl.job.admin.accessToken`.

The JVM heap is capped at 256 MB through `JAVA_OPTS`. The healthcheck is a
TCP check on 9999. The executor log shows a `Connection refused` stack trace
every 30 seconds from the registration retry; that is expected without an
admin.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
