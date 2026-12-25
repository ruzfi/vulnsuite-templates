# golang-pprof-debug-exposure

> Config-axis target: one small Go service built twice from the same source,
> differing only by one file that decides which listener serves
> `net/http/pprof`.

## Design
`src/` is a standard-library-only Go service (`ledger-api`, no module
downloads) built on the official `golang:1.27.5-alpine` image and run on
`alpine:3.23`, both pinned by digest and multi-arch. The profiler is the
genuine `net/http/pprof` package of that toolchain.

Importing `net/http/pprof` registers its handlers on `http.DefaultServeMux` as
a side effect of the import. `src/debug.go` is the only file that differs:

| | `publicMux()` | debug listener |
| --- | --- | --- |
| vulnerable | `http.DefaultServeMux`, so the public port serves `/debug/pprof/` | none |
| patched | a fresh `http.NewServeMux()` with only the app routes | `http.DefaultServeMux` (pprof) on `127.0.0.1:6060` |

The patched state overlays `files/patched/debug.go` onto the build context.
It keeps the profiler and moves it to a loopback-only listener, the
remediation the Go documentation describes, so the two builds differ by where
pprof is reachable and by nothing else.

The service carries two canaries. One is the value of the `-upstream-token`
argument in the image `CMD`. The other is a `session` profiler label
(`runtime/pprof.Do`) on the background worker goroutine, a value that exists
only in process memory.

## Verification
All probes are plain `GET` requests; none starts a CPU profile or a trace.

| request on the public port | vulnerable | patched |
| --- | --- | --- |
| `/api/status` (control) | 200, app JSON | same |
| `/debug/pprof/cmdline` | 200, the full NUL-separated argument vector including the `-upstream-token` canary | 404, canary absent |
| `/debug/pprof/goroutine?debug=2` | 200, the worker's stack (`main.(*ledgerWorker).run`) with its labels, including the `session` canary | 404 |
| `/debug/pprof/goroutine?debug=1` | 200, the same labels in the `# labels:` line | 404 |
| `/debug/pprof/` | 200, the profile index | 404 |

The patched state adds two `exec` probes that show the fix is a move to
loopback and not a removal:
- `wget` to `127.0.0.1:6060/debug/pprof/cmdline` inside the container returns
  the argument vector, so the profiler is still there for an operator.
- `wget` to the container's own non-loopback address gets `ok` from
  `:8080/healthz` (the address is right and the app answers on it) and
  `Connection refused` from `:6060`, so the debug listener is loopback-only.

What the endpoints disclose here is what the probes assert: arguments, stacks,
source paths and labels. The heap profile reports allocation sites and sizes,
not the contents of memory.

## Detection
`nuclei:go-pprof-debug` fired 3 of 3 on the vulnerable state and stayed silent
3 of 3 on the patched one (2026-12-25, nuclei v3.11.1). It requests
`/debug/pprof/heap?debug=1` and matches `heap profile:` and `Alloc` in a
`text/plain` 200 response, a different endpoint from the ones the verify
probes read.

`CVE-2019-11248` in the same checkout also requests `/debug/pprof/` and
matches generic pprof output, but it reports a Kubernetes kubelet CVE that
this target is not an instance of, so it was not run and is not listed.

## Building / running notes
The build sets `GOPROXY=off` and `GOTOOLCHAIN=local`: nothing is downloaded,
the pinned toolchain compiles the three files in `src/`. To refresh the
digests: `docker buildx imagetools inspect golang:1.27.5-alpine` and
`docker buildx imagetools inspect alpine:3.23`.

`/debug/pprof/profile?seconds=N` and `/debug/pprof/trace?seconds=N` run for
the requested duration on the vulnerable state. Keep `N` small when testing by
hand.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
