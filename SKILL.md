---
name: authoring-vulnsuite-templates
description: >-
  Turn a Nuclei template, an nmap script, or a newly published CVE into a vulnsuite
  target template (contract.yaml + files). Use when a user wants
  a vulnerable/patched target built for a specific vulnerability, especially a
  fresh CVE.
---

# Authoring a vulnsuite target template

You are helping build a **reproducible vulnerable target** the user can scan with
their own scanner. Your output is a template folder:

```
<product-surface>/<id>/
  contract.yaml                 the target contract (required)
  README.md                     optional; design/verify/detection notes + build/run nuance, no CVE facts
  files/common|vulnerable|patched/   overlay files, keyed by the state they feed
  src/                          build context for genuine upstream software
  build/                        build context for code we wrote (harness / sim)
```

The directory is one axis — the **product/surface you scan** (language runtimes →
`web-apps`, tagged `runtime`). The *finding class* is not a directory: set it in
`metadata.class` (`vuln` | `misconfig` | `exposure` | `default-login` |
`weak-crypto`). Name the folder — which is `metadata.id` — with the grammar
`<product>[-<version>][-<component>]-cve-<YYYY>-<NNNNN>[-<slug>]`. See the
[README](README.md#layout) for the full taxonomy and naming rules.

The scanner is not your concern. Your job is a target that (a) stands up in a
**vulnerable** state, (b) stands up in a **patched** state that differs by the
minimum that toggles the flaw, and (c) proves each state with an independent
`verify` probe. Then it must pass `vulnsuite validate`.

Read the existing templates in this repository for worked examples before writing.
The full field reference is `schemas/contract.schema.json` (and vulnsuite/docs/CONTRACT.md).

---

## Step 1 — gather the facts

From the CVE / Nuclei template / advisory, pin down:

- **Product and version** that carries the flaw. The exact version matters.
- **How it is fixed** — a newer version, a config change, or a code patch.
- **The vulnerability class** (traversal, RCE, auth bypass, info disclosure, …)
  and **CWE**.
- **A request or action that demonstrates it**, and the **observable result**
  (a status code, a string in the body, a banner). This becomes `verify`.
- **References**: the advisory and the fix commit/release.

If it is a Nuclei template, the `http`/`network` request and its `matchers` tell
you the demonstrating request and the observable — but see the hard rule in
Step 4: your verify probe must be written **independently**, not copied.

---

## Step 2 — choose the base and the state mechanism

**Prefer the real software (`fidelity: real`).** If a public image or a
buildable upstream source carries the flaw, run *that* -- with its real
database or dependencies as `sidecars` and a `seed` step that installs/seeds it
(e.g. a headless WordPress install + a published page driven with the image's
own `php`/CLI). Only fall back to a hand-written simulation (`fidelity:
simulated`, and a `-sim` id suffix) for bare-OS / device / protocol flaws that
no public image reproduces -- the `iot/` targets are the model. A real target
and a simulated one for the same CVE may coexist (the simulated one as an
offline/CI fallback).

If the target only runs on a particular host — a specific CPU arch, or
`/dev/kvm` for a nested VM (e.g. dockur/windows) — declare a `requires` block
(`arch`, `kvm`, `host_os`, `emulation`) so vulnsuite skips it with a reason on
hosts that cannot run it instead of hanging, and runs cross-arch images under
emulation. A `/dev/kvm` device must be matched by `requires.kvm`. If it needs
**CPU features** (AVX-512, BMI2...), list them in `requires.cpu_flags`
(`/proc/cpuinfo` names; this rules out emulation, since qemu lacks them); for
any other host precondition (kernel version, cgroup v2, a sysctl) add a
`requires.probe: { run, reason }` — a shell check run in the target's image
that skips the target when it exits non-zero. `vulnsuite host` shows what the
daemon's machine offers (vulnsuite v0.4.0+).

**If you cannot run the target** (the host lacks its CPU features, say), set
`verification: unverified` in `metadata` rather than a tag: `validate` warns,
`list -unverified` lists it, and someone with a suitable host turns it into
evidence with `vulnsuite stamp -t <id>` (writes `metadata.verified_on`; never
write that by hand; a second host's stamp adds a run, one per host). vulnsuite v0.5.0+.


Pick the cheapest mechanism that reproduces the flaw. This decides `base.kind`
and how each state is reached.

| Situation | `base.kind` | vulnerable | patched |
| --- | --- | --- | --- |
| Flaw is in a released version; fix is a newer version | `image` | base image (vulnerable tag) | `image:` override to the fixed tag |
| Flaw needs a config to be reachable | `image` | `overlay` a vulnerable config | `overlay` the fixed config |
| Flaw is an unreleased/RC commit | `source` (repo + commit) | build at commit | a fix `patch` (a per-state `image:` is rejected on a `source`/`build` base) |
| No public image reproduces it (custom device, IoT, protocol) | `build` (local `build/`) | build `build/` as-is | `overlay` a patched source file, or a `patch` |

Rules of thumb:

- Prefer `image` — it is the most portable. **Pin the digest**
  (`docker manifest inspect <img> -v | grep -m1 digest`); an unpinned base is a
  `validate` error. Pin the digest of every **per-state `image:` override** and
  every **sidecar** image too — since vulnsuite v0.3.0 they are errors too
  (`unpinned-state-image`, `unpinned-sidecar`).
- Use `overlay` when the same image is vulnerable or not depending on config
  (Apache mod_status, an aliased directory, a `requirepass`). `overlay[].src`
  is relative to the template folder, `overlay[].dest` is a plain path (no
  whitespace, quotes or `$`), and `overlay[].mode` is four octal digits
  (`"0755"`).
- Use `build` for anything with no reproducible public image — IoT devices,
  bespoke protocols, a vulnerable app you simulate in Python/Go sockets. The
  whole build context lives in the template's `build/` (reserve `src/` for a
  context that builds the genuine upstream software).
- `patched` should differ from `vulnerable` by the **minimum**. If the diff is
  large, the discrimination test is measuring more than the vulnerability.
- **A ready-made vulnerable environment already exists for many CVEs.** Check
  **[vulhub/vulhub](https://github.com/vulhub/vulhub)** before writing a build
  context: it publishes one Docker environment per CVE as `vulhub/<product>:<tag>`
  (MIT, © phith0n), each standing up genuine upstream software in a documented
  vulnerable configuration — a valid `fidelity: real` base. When you use one:
  - cite it in `metadata.references` as
    `https://github.com/vulhub/vulhub/tree/master/<product>/<CVE-YYYY-NNNNN>`,
    and note the provenance in the target's README under `## Provenance`;
  - use the published image, not a copy of their Dockerfile or PoC payload —
    write the `verify` probe yourself from the advisory (step 4);
  - `vulhub/*` images are `linux/amd64` only, so add
    `requires: { arch: [amd64], emulation: true }`;
  - if the patched side is an upstream release image, the two states differ by
    more than the fix — say so in the README, or prefer a same-family pair.

---

## Step 3 — write the contract

Skeleton (fill every TODO):

```yaml
apiVersion: vulnsuite/v1
kind: Target
metadata:
  id: <product>[-<version>]-cve-YYYY-NNNNN[-<slug>]   # = folder name; one CVE here
  summary: <one line: what and how>
  vuln_refs: [CVE-XXXX-XXXXX]        # every CVE; or VS-<SLUG> for a sim/misconfig with no CVE
  cwe: [CWE-NN]
  severity: critical|high|medium|low
  class: [vuln]                      # vuln|misconfig|exposure|default-login|weak-crypto (multi-valued)
  # group: <family>                  # variant group: same vuln, many members (see below); shared handle
  # primary: true                    # on exactly ONE member of the group — the canonical one
  # variant: <discriminator>         # this member's label in the group, unique (e.g. version-upgrade, alpine-3-24)
  tags: [<product>, <class>]         # add `runtime` for a language-runtime flaw; `heavy` for an image over ~1 GB compressed, a VM, or a first build/boot over ~10 min
  references: [<advisory>, <fix>]
  maintainer: <you>
  added: "YYYY-MM-DD"
  # updated: "YYYY-MM-DD"            # set only when editing an existing target
base:
  kind: image                         # image | source | build
  image: <image:tag>
  digest: sha256:<pin-it>
service:
  ports: [ { container: <port>, protocol: http } ]
  healthcheck: { http: { path: /, status: 200 }, timeout: 60s }
states:
  vulnerable:
    # overlay / patch / image / environment as chosen in Step 2
    verify:
      - http: { raw_path: "<demonstrating request>", status: 200, body_matches: "<proof>" }
  patched:
    image: <fixed-tag>                # or overlay/patch
    verify:
      - http: { raw_path: "<same request>", status_in: [403,404], body_absent: "<proof>" }
```

Notes:

- The comments in this skeleton are guidance for you; **do not ship them**.
  The finished `contract.yaml` is data-only, with no prose comments. Put the
  rationale (state design, what each probe proves, scanner results, digest
  refresh commands) in the target's `README.md` instead, using the template in
  [CONTRIBUTING.md](CONTRIBUTING.md#optional-per-target-readme). Keep CVE facts
  and variant-group facts out of the README; they live in `metadata`.
- `raw_path` is sent **verbatim** — use it for traversal/encoding payloads so the
  bytes survive. `path` is fine for ordinary requests (it may include a query).
- Probe kinds: `http` (request: `method` / `path` or `raw_path` / `headers` /
  `body`; assertions: `status` / `status_in` / `body_matches` / `body_absent` /
  `header_matches` / `header_absent`), `tcp` (send / banner_matches), `exec` (run
  inside the container). Exactly one kind per probe.
  - `header_matches: { Name: <regex> }` and `header_absent: [Name, ...]` assert on
    **response** headers — use them for header-based findings: CORS
    (`Access-Control-Allow-Origin` reflected + `Allow-Credentials: true`),
    open-redirect (`Location: ^https?://evil`), missing security headers, cookie
    flags. A header match counts as a strong assertion (no `weak-verify` warning).
- Per-state `environment`, `command`, and `overlay` let one image serve both
  states (e.g. redis run with a per-state `redis.conf`).
- **Race conditions** — verify with a `sequence` probe (vulnsuite v0.4.0):
  ordered steps `exec` (add `container: <sidecar>` to run in a driver
  sidecar), `freeze: {}` / `resume: {}` (pause the target), `sleep: { ms }`,
  `expect_sanitizer: { kind, frame }` or `none`, and `expect_log: <regex>`,
  with `attempts` / `min_hits` / `timeout`. Sanitizer steps need
  `service.sanitizer.log_dir` (a `0777`/`1777` directory the ASan
  `log_path` writes into). Nothing may run in or connect to the target while
  it is frozen, and patched should carry an `expect_log` positive control.
  A driver sidecar can be **built** from the template
  (`build: { context: sidecars/driver }` instead of `image`/`digest`).
- **Contract shape rules (vulnsuite v0.3.0/v0.4.0)** — the validator is strict, so
  write the contract this way: `overlay[].src`, `patch`, `base.context` and
  `base.dockerfile` are relative paths inside the template folder (no absolute
  path, no `..`); `environment` keys are plain variable names
  (`^[A-Za-z_][A-Za-z0-9_.-]*$`) and their values carry no control characters;
  `service` declares the ports the healthcheck and the verify probes use, and a
  probe `port` is 1-65535 with a `timeout` above 0; the file holds a single
  YAML document with strict types (quote a number that should be a string:
  `FOO: "1"`); and one folder carries one contract (`contract.yaml` — a
  sibling `contract.yml` is ignored with a `shadowed-contract` warning).
  A `source` base pins a full 40-character commit id, not a branch or a tag.
  Since v0.4.0: a per-state `image:` only on an `image` base; `vuln_refs` and
  dates are well-formed (`CVE-YYYY-NNNN`, lower-case `GHSA-...`, real
  calendar dates); required strings are non-empty; an `overlay[].dest` does
  not end in `/`; and `run`/`build` refuse a template `validate` rejects.
- **Variant group** (optional) — if this target is one of several members of the
  *same* vulnerability (different runtimes, remediation strategies, or distro
  branches), give every member the same `group` handle, set `primary: true` on
  exactly one, and a unique `variant` on each (`^[a-z0-9]+(-[a-z0-9]+)*$` — no
  dots, so `alpine-3-24`, not `alpine-3.24`). `-t <group>` then runs the primary
  and `-t <group> -variants` the whole family. See
  [Authoring a variant group](CONTRIBUTING.md#authoring-a-variant-group).

---

> For a flaw that needs a multi-step protocol exchange (FTP SITE commands,
> SMTP, a line protocol), use a `net` verify probe: an ordered list of
> send/expect steps over one connection. Reproduce the scanner's detectable
> response (e.g. mod_copy's "Copy successful") on the vulnerable state and the
> refusal on the patched state.

## Step 4 — write the verify probes (the one hard rule)

**A verify probe must be independent of the scanner's detection logic.** Do not
copy the Nuclei matcher. If your verify sends the same request and greps the same
string the scanner does, you have only proven the scanner agrees with itself, and
the target could be entirely wrong while every scan "passes".

Write verify from the **advisory and first principles**:

- Vulnerable state: demonstrate the *impact*. Read a file that should be
  unreachable and assert its contents (`root:.*:0:0:`), trigger the injected
  command and assert its output (`uid=`), reach the unauthenticated endpoint and
  assert the secret it leaks.
- Patched state: the **same request** now fails — asserted by a different status
  (`status_in: [403,404]`) and by `body_absent` of the proof string.

A good pair reads like: "vulnerable returns 200 with `root:...:0:0:`; patched
returns 404 and the body does not contain `root:...:0:0:`."

### The target must reproduce the scanner's fingerprint — even though verify is independent

These two rules live together and are easy to confuse:

- The **verify probe** is independent (above) — it proves the vuln from first
  principles, not by copying a matcher.
- The **target itself** must, when you want a specific scanner to detect it,
  reproduce that scanner template's *exact fingerprint*: the path it requests, the
  words/regex it matches in the body, the response headers it checks, and the
  status. A scanner matcher is extremely specific — e.g. Nuclei's `prometheus-metrics`
  needs a body word like `process_start_time_seconds` **and** the absence of certain
  other words **and** status 200; its `phpinfo-files` needs both `PHP Version` **and**
  `PHP Extension`; `springboot-env` needs `applicationConfig`/`activeProfiles` **and**
  `server.port` **and** a JSON content-type. A generic simulation that only conveys
  the *idea* of the vuln will not trip it.

So when porting from a Nuclei template: open the template, read its `path`,
`matchers` (words/regex/status/headers, and `matchers-condition`), and make the
target's vulnerable response satisfy every matched condition — while the patched
response fails at least one. Then record it:

```yaml
metadata:
  detection: scanner            # this target reproduces a real template's fingerprint
  detected_by: ["nuclei:laravel-env"]   # which one(s)
```

If **no** public template exists for the class (many IoT/device flaws, generic
default-logins, open-redirect, GraphQL introspection), mark it and don't expect a
stock scanner to find it:

```yaml
metadata:
  detection: custom-only        # validate with your own probes, not a stock scanner
```

If a public template *could* exist (a real CVE in real software, a reproducible
misconfiguration) but none does, do not mark it `custom-only`: leave
`detection` unset so `vulnsuite validate` reports the gap (`no-detected-by`),
and treat the target you just built as the test bed for writing the missing
nuclei template — verify it against both states, contribute it to
https://github.com/projectdiscovery/nuclei-templates, then add `nuclei:<id>` to
`detected_by`. `vulnsuite info <id>` with a local nuclei-templates checkout
suggests candidates by CVE first, so check those before writing a new one.

Verify by running the actual scanner against both states: the template must fire on
`vulnerable` and stay silent on `patched`. (The `scanner`-tagged sims in this repository were
checked against real Nuclei v3 this way.)

---

## Step 5 — the `build` sim pattern (custom / IoT / fresh-CVE-no-image)

When nothing public reproduces it, simulate the vulnerable behaviour in a small
service. This is the pattern the IoT templates use.

```
iot/<id>/
  contract.yaml
  build/                 # code we wrote, so build/ (not src/, which is upstream's)
    Dockerfile           # FROM python:3.12-alpine; COPY app.py; CMD [...]
    app.py               # the VULNERABLE service
  files/
    patched/
      app.py             # the fixed service (overlaid onto the build context)
```

- `base: { kind: build, context: build }`.
- `vulnerable` builds `build/` as-is.
- `patched` overlays the fix: `overlay: [ { src: files/patched/app.py, dest: app.py } ]`.
  vulnsuite copies the context, replaces `app.py`, and builds.
- Keep the two apps identical except for the vulnerable code path, so the only
  difference is the flaw.
- Make the sim faithful to the real vulnerability class, not a toy: real
  endpoints, real-looking data, the actual sink (a shell for command injection,
  an unguarded route for auth bypass).

You can prove a sim works without Docker: run `app.py`, run the vulnerable verify
against it (expect pass); run `app_patched.py`, run the patched verify (expect
pass). Do that before shipping.

---

## Step 6 — validate

```
vulnsuite validate -t <id>
vulnsuite run vulnerable -t <id>     # verify: ok
vulnsuite run patched   -t <id>     # verify: ok (the flaw is gone)
```

`validate` must be clean (warnings about an unpinned digest are the only
acceptable ones during authoring — pin before merging). Both runs must print
`verify: ok`. If `run vulnerable` shows a verify failure, the target is not
actually vulnerable and the template is wrong — fix it before anything scans it.

---

## Container hardening — when an image won't boot

Targets run with Docker's **default capabilities** + `no-new-privileges` (not
`cap-drop ALL` — see the README). Most images just work. If `vulnsuite run` fails at
startup with a permission error, the image's entrypoint needs something the
default set doesn't cover, or it refuses to run as root:

| Startup error | Cause | Fix in `service:` |
| --- | --- | --- |
| `chroot: ... Operation not permitted` | entrypoint drops root via `chroot --userspec` (elasticsearch) | `user: "1000:0"` (skip the root path), or `cap_add: [CAP_SYS_CHROOT]` |
| `su-exec`/`gosu: Operation not permitted` | drops root→service user (redis, couchdb) | run as that user, e.g. `user: "999:0"`, or `cap_add: [CAP_SETUID, CAP_SETGID, CAP_CHOWN]` |
| `make_sock: could not bind to :80` | binding a privileged port as non-root without the cap | usually already covered by the default set; if you dropped caps, `cap_add: [CAP_NET_BIND_SERVICE]` |

Prefer `user:` over `cap_add:` when the image has a valid non-root runtime user —
it needs zero extra caps and runs the vulnerable service unprivileged. Reach for
`cap_drop: [ALL]` only for a hand-audited target where you then `cap_add` back the
exact caps it needs.

---

## Worked example: a freshly published CVE

> "CVE-2025-XXXXX: Acme Portal 3.2.0 exposes `/api/debug/env` without auth,
> leaking `DB_PASSWORD`. Fixed in 3.2.1."

1. Facts: product Acme Portal, version 3.2.0, class info-disclosure (CWE-200),
   fix = 3.2.1, demonstrating request `GET /api/debug/env`, proof `DB_PASSWORD`.
2. Base: an `image` if `acme/portal:3.2.0` exists — vulnerable = that tag,
   patched = `image: acme/portal:3.2.1`. If no image exists, a `build` sim of the
   endpoint.
3. Contract: id `acme-portal-3.2.0-cve-2025-xxxxx`, ports 8080/http, references
   the advisory + the 3.2.1 release.
4. Verify vulnerable: `GET /api/debug/env` → 200, `body_matches: "DB_PASSWORD"`.
   Verify patched: same request → `status_in: [401,404]`, `body_absent: "DB_PASSWORD"`.
5. `vulnsuite validate` → pin the digest → `vulnsuite run vulnerable/patched` → both
   `verify: ok`.

---

## Authoring a suite (a curated set)

A **suite** is a named list of selectors vulnsuite stands up in one run — a
pentest profile, a regression set, a demo. Drop a file at `suites/<name>.txt`;
it is fetched with the repo and referenced as `vulnsuite run -t suite:<name>`
(the `suite:` prefix is required — a bare handle never hits a suite).

One **selector per line** (`#` comments and blank lines ignored); each line is:

```
# php-rce — PHP remote-code-execution targets.   # leading comments = description
php2shell                      # a GROUP HANDLE -> its primary (all members with -variants)
grafana-8.3.0-cve-2021-43798   # an exact id
web-apps                       # a category (every target in the folder)
suite:misconfig-sweep          # a nested suite (cycles are rejected)
-class misconfig               # a FILTER line: every target matching (same filters as `list`)
```

Lines **union** into one de-duplicated, order-stable set; filters on one line
AND, separate lines OR. Prefer a **group handle or a filter** over a long list of
ids so the suite tracks the corpus as it grows. Keep CVE facts out — a suite
references targets by selector only. Then:

- Regenerate the index: `python3 scripts/gen_suites.py` (it also lints — a
  selector that matches nothing, an unknown nested suite, or a cycle fails).
- Full format: [schemas/suite-format.md](schemas/suite-format.md); worked
  guidance: [CONTRIBUTING.md#authoring-a-suite](CONTRIBUTING.md#authoring-a-suite).

---

## Checklist before you finish

- [ ] `id` equals the folder name and follows the grammar
      `<product>[-<version>][-<component>]-cve-<YYYY>-<NNNNN>[-<slug>]`; one CVE in the id, all in `vuln_refs`.
- [ ] The folder sits under its **product/surface** category; the finding class is in `metadata.class`, not the path.
- [ ] `base` is pinned (image digest, source commit, or a self-contained build).
- [ ] `vulnerable` and `patched` differ by the minimum that toggles the flaw.
- [ ] Each state has a `verify` probe written independently of any scanner matcher.
- [ ] Vulnerable verify asserts the impact; patched verify asserts it is gone.
- [ ] `references` link the advisory and the fix.
- [ ] `contract.yaml` has no prose comments; any rationale is in `README.md` (no CVE facts there).
- [ ] `vulnsuite validate -t <id>` is clean; both `vulnsuite run` states show `verify: ok`.
