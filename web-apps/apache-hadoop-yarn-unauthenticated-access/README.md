# apache-hadoop-yarn-unauthenticated-access

> Config-axis target: one Apache Hadoop image in both states, a single-node
> YARN cluster whose ResourceManager web endpoints either serve every client
> as the static user (the default) or sit behind Hadoop's HTTP authentication
> filter with anonymous access disallowed.

## Design
Not a version bug. `src/` builds one image from the official Apache Hadoop
binary release, and both states run it:

- `Dockerfile`: the multi-arch `eclipse-temurin:11-jre-jammy` image pinned by
  digest, plus the release tarball named in `hadoop-release`, checked against
  the SHA-512 Apache publishes and a recorded SHA-256. The documentation, the
  tools module, the shaded client jars and the x86-64 native libraries are
  left out; nothing else is changed. The daemons run as the unprivileged user
  `hadoop`.
- `vs-yarn-start` starts one NodeManager and one ResourceManager in the same
  container. There is no HDFS: `fs.defaultFS` is `file:///`, which is enough
  for applications that ship no files.
- `yarn-site.xml` (both states) only sizes the node for a small container
  (2048 MB, 2 vcores, 128 MB minimum allocation), turns the virtual memory
  check off and lets the NodeManager stay healthy on a nearly full disk. It
  sets nothing about security.
- `vs-yarn-probe` is the verify probe (bash and curl).

The states differ in `core-site.xml` alone:

| state | `core-site.xml` | effect |
| --- | --- | --- |
| vulnerable | `fs.defaultFS` only | Hadoop's defaults apply. `hadoop.http.filter.initializers` is `StaticUserWebFilter`, so every HTTP request to the ResourceManager is treated as the user `dr.who` and the REST API accepts application submissions from anyone who can reach port 8088. |
| patched | adds `hadoop.http.filter.initializers=org.apache.hadoop.security.AuthenticationFilterInitializer`, `hadoop.http.authentication.type=simple`, `hadoop.http.authentication.simple.anonymous.allowed=false` | every web endpoint of the ResourceManager answers a request that carries no identity with `401` and `WWW-Authenticate: PseudoAuth`. |

The patched state is the smallest configuration change that makes the
ResourceManager refuse anonymous requests, and it is what this target can
show without a KDC. It is not a production fix: `simple` (pseudo)
authentication only makes the caller state a user name in the `user.name`
query parameter and does not check it, so it stops clients that send no
identity (which is how this misconfiguration is found and abused in the wild)
but not a client that invents a name. A real deployment enables Hadoop secure
mode (`hadoop.security.authentication=kerberos` with Kerberos/SPNEGO on the
HTTP endpoints, `hadoop.http.authentication.type=kerberos`), restricts
submission with queue ACLs, and keeps port 8088 off untrusted networks.

## Verification
An `http` probe reads `/ws/v1/cluster/info` with no credentials, and an `exec`
probe (`vs-yarn-probe`) walks the application submission API on
`127.0.0.1:8088`:

| step | vulnerable | patched, no identity | patched, `user.name=vsops` (control) |
| --- | --- | --- | --- |
| `GET /ws/v1/cluster/info` | 200 JSON with the Hadoop version | 401, `WWW-Authenticate: PseudoAuth` | not probed |
| `POST /ws/v1/cluster/apps/new-application` | 200, an application id is issued | 401 | 200, an application id is issued |
| `POST /ws/v1/cluster/apps` | 202, the application is accepted | 401 | 202 |
| launch command on the node | runs: the marker file appears | does not run: no marker after 5 seconds | runs: the marker file appears |
| application record | user `dr.who`, state `FAILED` | none | user `vsops`, state `FAILED` |

The submitted application has no files and one launch command,
`echo vs-yarn-$((7*191)) by $(id -un) > /tmp/vs-yarn-marker-<application id>`.
The ResourceManager schedules its first container on the NodeManager, which
runs the command through bash. The probe waits up to 90 seconds for the
marker, prints its content (`vs-yarn-1337 by hadoop`: the arithmetic was
evaluated by the shell and the command ran as the NodeManager's user), and
deletes it. The command exits at once without registering an application
master, so YARN marks the single attempt (`max-app-attempts` is 1) and the
application as `FAILED`; the probe waits for that final state, so nothing is
left running. Finished application records stay in the ResourceManager's
memory until the container stops.

On patched, the anonymous client gets 401 for both POST requests (the second
one with a made-up application id), and the probe confirms that no marker
appears. The control repeats the walk while stating a user name and succeeds,
so the refusals come from the authentication filter and not from a broken
cluster.

## Detection
nuclei v3.11.1, 2026-12-25, three runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:hadoop-unauth-rce` | 3/3 | 0/3 |
| `nuclei:yarn-resourcemanager-rce` | 3/3 | 0/3 |
| `nuclei:yarn-manager-exposure` (panel) | 0/3 | 0/3 |
| `nuclei:hadoop-exposure` (panel) | 0/3 | 0/3 |

Both detecting templates send an anonymous `POST` to
`/ws/v1/cluster/apps/new-application` and look for the application id in a
200 response; they reserve an id on every run but submit nothing. On patched
the request gets 401. `yarn-manager-exposure` looks for the lower-case words
`logged in as: dr.who` on `/cluster/cluster`, while Hadoop 3.4 prints
`Logged in as: dr.who`, so it stays silent on the vulnerable state as well.
`hadoop-exposure` looks for the HDFS NameNode page, which this target does not
run.

## Building / running notes
The build downloads the release tarball (about 515 MB) from the Apache
download CDN and falls back to `archive.apache.org`, which keeps every release
but is slow; both copies are checked against the same checksums. To move to
another release, update the three values in `src/hadoop-release` (Apache
publishes the SHA-512 next to the tarball) and the version in the first
verify probe.

The image is about 915 MB uncompressed (about 350 MB compressed). The two JVMs
are capped at a 256 MB heap each. The healthcheck is a TCP check on 8088
because the patched state answers every unauthenticated HTTP request with 401;
the port opens a second or two before the NodeManager registers, and an
application submitted in that window simply waits for the node.

The x86-64 native libraries are removed so that both architectures run the
same pure Java code paths (Hadoop logs one `NativeCodeLoader` warning).

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
