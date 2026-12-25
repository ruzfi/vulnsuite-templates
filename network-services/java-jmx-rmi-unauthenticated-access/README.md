# java-jmx-rmi-unauthenticated-access

> Config-axis target: the official Tomcat image in both states with the JDK's
> out-of-the-box remote JMX agent on port 9010, differing only by
> `com.sun.management.jmxremote.authenticate` (off, or on with a password and
> an access file).

## Design
Not a version bug. The JDK's remote management agent gives every client that
connects the full `MBeanServerConnection` unless authentication is turned on,
and an MBean server is a code execution surface: a client may register a
`javax.management.loading.MLet` and have it load classes from a URL, or call
the `com.sun.management:type=DiagnosticCommand` operations that load an agent
library (`jvmtiAgentLoad`), add compiler directives from a file
(`compilerDirectivesAdd`) or dump the system properties
(`vmSystemProperties`).

Both states run the multi-arch `tomcat:9.0.116-jdk21` image pinned by digest
(Temurin 21) with nothing deployed, and pass the agent flags through
`CATALINA_OPTS`, the way Tomcat's monitoring guide describes. This is the
JDK agent, not Tomcat's `JmxRemoteLifecycleListener`.

- vulnerable: `jmxremote.port=9010`, `jmxremote.rmi.port=9010`, `ssl=false`,
  `authenticate=false`.
- patched: the same flags with `authenticate=true`,
  `files/patched/jmxremote.password` (mode 0600, as the JDK requires) and
  `files/patched/jmxremote.access`: `vsmonitor` is `readonly`, `vscontrol`
  is `readwrite`. The passwords are long random strings that are in no
  scanner wordlist. The JDK replaces the clear-text passwords in the
  container's copy of the file with salted SHA3-512 hashes at startup.

The RMI server port is pinned to the registry port, so one port carries the
whole exchange. `java.rmi.server.hostname` is left unset, as in most real
exposures: the stub the registry hands out carries the container's own
address and port 9010. An alias would not resolve in `-expose host` mode,
where the container sits on the default bridge, and `127.0.0.1` would break
every client on the target network.

The other two files, `files/common/VsJmxProbe.java` and
`files/common/vs-jmx-probe`, are the verify probe, overlaid into both states.

What the patched state does and does not cover:

- `readwrite` without a `create` clause cannot register MBeans, so the MLet
  route is closed for `vscontrol`, but it may still invoke every operation
  of the existing MBeans, `DiagnosticCommand` included. A control role is as
  powerful as the process; the fix is that it now needs a password.
- `ssl=false` in both states, so the patched credentials travel in clear
  text, and the RMI registry itself still answers anyone (it only hands out
  the stub).

## Verification
A `net` probe from outside sends the JRMP handshake (`JRMI`, version 2,
stream protocol) to 9010 and expects the `ProtocolAck` in both states: the
RMI endpoint is reachable either way. Everything else is an `exec` probe,
`vs-jmx-probe`, which runs `VsJmxProbe.java` on the image's JDK (single-file
source launch, plain `javax.management.remote`) against the container's
non-loopback address:

| step | vulnerable, no credentials | patched, no credentials | patched, `vsmonitor` | patched, `vscontrol` (control) |
| --- | --- | --- | --- | --- |
| connect | ok | `SecurityException: Authentication failed! Credentials required` | ok | ok |
| read `java.lang:type=Runtime` `VmName` and `Catalina:type=Server` `serverInfo` | both values | not reached | both values | both values |
| list `jvmtiAgentLoad`, `compilerDirectivesAdd`, `vmSystemProperties` in the `DiagnosticCommand` MBeanInfo | listed | not reached | listed | listed |
| invoke `DiagnosticCommand.vmVersion` | the JVM version string | not reached | `Access denied! Invalid access level` | the JVM version string |
| register and unregister an `MLet` MBean | registered, then removed | not reached | `Access denied! Invalid access level` | `Access denied! Invalid access level` |

A fifth run on patched sends `vscontrol` with a wrong password and expects
`Authentication failed! Invalid username or password`.

The probe is benign. `vmVersion` only returns a string. The three dangerous
operations are read from the MBean's metadata and never invoked. The `MLet`
is registered under `vulnsuite:type=VsProbeMLet` with an empty URL list and
unregistered in the same run; no class is loaded through it. The step shows
that an anonymous client holds the permission the MLet route needs. The
`vscontrol` run shows the patched agent is up and still serves operations,
so the refusals come from authentication and the access file and not from a
broken or filtered service.

The same probe pointed at the container address from a second container
gave the same lines in both states (2026-12-25), so the stub address works
for a client that is not on the target itself.

## Detection
`custom-only`. The installed nuclei templates (v3.11.1, 2026-12-25) have no
check for an unauthenticated JMX connector: the JMX matches in the checkout
are HTTP consoles (JBoss `jmx-console`, Jolokia) and the unrelated
deserialization check for Tomcat's JMX listener. One run of the `network`
and `javascript` folders against port 9010 reported nothing on either state.

`java-rmi-detect` (`network/detection`, info) is the nearest template and
only says that an RMI endpoint answers. As published it was silent on both
states, 0/3 each: it requires the length byte `0x0e` in the `ProtocolAck`,
which is the length of the client address the server echoes back, so it
only fires when the scanner's address is 14 characters long (it was
`192.168.215.1`, 13, here). A local copy that accepts any dotted-quad
length fires on both states, 3/3 each, as it should: the registry is open
in both and does not tell them apart.

A check for this finding has to speak RMI past the handshake: look up
`jmxrmi` in the registry, call `newClient(null)` on the returned
`RMIServer` stub and tell a connection id (vulnerable) from
`SecurityException: Authentication failed! Credentials required`
(patched).

## Building / running notes
The base is multi-arch and Tomcat starts in a few seconds; the healthcheck waits for the HTTP connector on 8080, which
opens after the Catalina MBeans are registered. The probe compiles its
source on each run, so each `exec` probe takes a few seconds.

Port 9010 is the primary port. A JMX client follows the stub to the
container address on port 9010, so it needs a route to the container: any
client on the target network, or the Docker host on Linux. A client that
can only reach a published port has to be told to ignore the stub's
address (most JMX attack tools have such an option).

To refresh the pinned digest:

```bash
docker buildx imagetools inspect tomcat:9.0.116-jdk21 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
