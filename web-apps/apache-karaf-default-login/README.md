# apache-karaf-default-login

> Config-axis target: the same Apache Karaf build in both states, with the
> web console installed and the `karaf` administrator account enabled. The
> states differ in one line of the realm file: that account's password.

## Design
Not a version bug. Karaf authenticates its web console, its SSH console and
JMX against one JAAS realm, `karaf`, backed by `etc/users.properties`. The
manual documents a `karaf` user with the password `karaf` in the
`admingroup` group, whose roles include `admin` (required by the web
console) and `ssh`.

What the chosen release (the official `apache/karaf` image) ships, and what
this target changes in both states:

| item | shipped | this target |
| --- | --- | --- |
| `etc/users.properties`, the `karaf` user line | present, commented out (`#karaf = karaf,_g_:admingroup`) | uncommented |
| `etc/users.properties`, the `admingroup` line | present, commented out | uncommented |
| `featuresBoot` in `etc/org.apache.karaf.features.cfg` | no `http`, no `webconsole` | `http` and `webconsole` appended |
| bundles of those two features | not in `system/`, fetched from Maven Central on install | placed in `system/` at build time |
| SSH console | boot feature, `0.0.0.0:8101` | unchanged |

So out of the box this release has no account at all: the web console is
not installed and the SSH console refuses every password. The finding
exists once an operator removes the two `#` characters to get a login, the
account the manual describes, and installs the web console, without
choosing a password of their own.

| file | vulnerable (`src/`) | patched (`files/patched/`) |
| --- | --- | --- |
| `users.properties` | the image's file with the two lines uncommented (`karaf = karaf`) | the same file with the `karaf` password set to a long random one |

The patched state is the plain remediation: the account keeps its name,
group and roles, and both consoles stay installed, reachable and working.
Only the well-known pair stops opening them.

## Verification
HTTP probes from outside the container, a banner read on the SSH port, then
one exec probe (`/opt/vs/vs-console-probe.sh`) that talks to both consoles
over the container's own network address, never over loopback. Its SSH
logins use the SSH client that ships with Karaf (`bin/client`) in batch
mode.

| request | vulnerable | patched |
| --- | --- | --- |
| realm file against the image's copy kept in the build | the two lines uncommented, nothing else | the same two lines, with the `karaf` password changed |
| port 8101 | an `SSH-2.0-` banner | the same |
| `/system/console/bundles`, no credentials | 401 with the `karaf` Basic challenge | 401, same challenge |
| `/system/console/bundles` as `karaf` with a wrong password | 401 | 401 |
| `/system/console/bundles` as `karaf:karaf` | 200, the Bundles page | 401 |
| `/system/console/bundles.json` as `karaf:karaf` | 200, the bundle list including the web console's own bundle | 401 |
| SSH as `karaf` with a wrong password | refused | refused |
| SSH as `karaf:karaf`, command `system:version` | the release version | refused |
| `/system/console/bundles` and `bundles.json` with the patched password (control) | not applicable | 200, the Bundles page and the bundle list |
| console and SSH with the password in the realm file, read by the exec probe (control) | 200 and the version (it is `karaf`) | 200 and the version |

The 401 without credentials and with a wrong password on the vulnerable
state shows the console is not simply open: the default password is what
lets a client in. The Bundles page is the one that installs, starts and
stops bundles, and the SSH session runs a shell command, so reaching either
as an administrator is the impact. The probes only read: they list bundles
and ask for the version. Nothing is installed, started or changed, so the
probe can be repeated.

The patched assertions are positive. `karaf:karaf` is refused with 401 on
the web console and refused on SSH, while the same requests with the
patched password answer 200 and return the version. That control shows both
consoles are up, reachable and working, so the refusals come from the
changed password and not from a closed port or a missing feature.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:karaf-default-login` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It requests `/system/console` with
  `karaf` / `karaf`, follows the redirect to the Bundles page and wants its
  title and the menu's log out link.
- `nuclei:apache-karaf-panel` (info) fires on both states (3/3 each), as
  expected for a fingerprint: it reads the `karaf` realm from the Basic
  challenge.

## Building / running notes
The base is the official multi-arch `apache/karaf` image pinned by its index
digest in `src/Dockerfile`, so the target builds and runs natively on amd64
and arm64. The build downloads the 29 artifacts of the `http` and
`webconsole` features (Karaf's web console and http bundles, Pax Web, Jetty,
the servlet API, two Pax Web configuration files) from Maven Central by
their release coordinates and checks each against `src/SHA256SUMS`. That
file was computed after checking every artifact against its published
`.sha1` file. The container downloads nothing: it was started with no
network during authoring and installed both features from `system/`.

The `sed` edit of `featuresBoot` in the Dockerfile is followed by a `grep`
for the expected result, so the build fails if upstream's file changes
shape. Only the web console (8181) and the SSH console (8101) are published.
The image's other ports (JMX on 1099 and 44444) run as shipped and
authenticate against the same realm, but are not used here.

Password storage in the realm file is plain text in both states, as shipped
(`encryption.enabled = false` in `etc/org.apache.karaf.jaas.cfg`).

To refresh the base digest:

```bash
docker buildx imagetools inspect apache/karaf:4.4.12
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
