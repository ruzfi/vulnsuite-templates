# java-jdwp-remote-debug-exposure

> Config-axis target: the same stock Tomcat image in both states, differing only
> by whether the JVM is launched with the JDWP debug agent bound to every
> interface.

## Design
The official `tomcat:9.0.125-jdk17-temurin-noble` image (pinned by digest,
multi-arch) serving Tomcat's own default ROOT webapp, copied from the
`webapps.dist` directory the image ships. No application code is added.

| | launch | JVM option |
| --- | --- | --- |
| vulnerable | `catalina.sh jpda run` with `JPDA_ADDRESS=*:8000` | `-agentlib:jdwp=transport=dt_socket,address=*:8000,server=y,suspend=n` |
| patched | `catalina.sh run` (the image default) | none |

`catalina.sh jpda` is Tomcat's documented way to start under a debugger. Its
default address is `localhost:8000`; setting `JPDA_ADDRESS` to `*:8000` (or, on
Java 8 and older, to a bare `8000`) is what puts the agent on every interface.
JDWP has no authentication, so anything that reaches the port is a debugger.

The patched state removes the agent rather than rebinding it to loopback: a
production JVM should not carry a debug agent at all, and with the agent gone
the port refuses on every address, which the probe can assert. The app port
(8080) is the primary port and the readiness check; the agent is on a
secondary port, 8000, declared with `publish: true` so `-expose host`
publishes it for a scanner.

## Verification
- Both states: an HTTP probe reads the Tomcat welcome page, so the app serves
  identically with and without the agent.
- Vulnerable: a `net` probe sends the 14 ASCII bytes `JDWP-Handshake` to port
  8000 and expects the same bytes echoed, the handshake from the JDWP
  specification.
- Both states: an `exec` probe reads the command line of PID 1 and asserts the
  `-agentlib:jdwp` option with `address=*:8000` is present (vulnerable) or that
  no JDWP option is present (patched).
- Both states: `/opt/vs/JdwpProbe.java` is a small JDI client run with the
  image's own JDK (`java /opt/vs/JdwpProbe.java`). It attaches to port 8000 on
  the container's non-loopback address, so a successful attach shows the agent
  is not loopback-only. It then prints what it saw:

| step | vulnerable | patched |
| --- | --- | --- |
| control: `GET /` | 200, welcome page served | same |
| attach to `<container address>:8000` | attached to `OpenJDK 64-Bit Server VM`; a breakpoint at `CoyoteAdapter.service` pauses one request thread (`http-nio-8080-exec-N`); `Math.multiplyExact(7, 191)`, `String.valueOf` and `String.concat` invoked in that thread return `vs-jdwp-1337`; `System.getProperty("sun.java.command")` returns `org.apache.catalina.startup.Bootstrap`; the breakpoint is removed, the debugger detaches and the paused request completes with 200 | connection refused on the container address and on 127.0.0.1 |

Method invocation over JDWP needs a thread suspended by an event, which is why
the probe sets a breakpoint and sends itself one request to hit it. The `main`
value shows the methods ran in the Tomcat JVM and not in the probe's own
process. The invoked methods have no side effects, only the single request
thread is suspended, and the session is detached, so Tomcat keeps serving. The
same primitive with `Runtime.exec` is the known code execution path.

A host-side `tcp closed` probe cannot be used for the patched state: in
`-expose host` mode Docker's port proxy accepts connections on a published port
even when nothing listens behind it.

## Detection
`nuclei:jdwp-detect` fired 3 of 3 on the vulnerable state and stayed silent
3 of 3 on the patched one (2026-12-25), run against the published address of
container port 8000. The template sends the handshake and a
`VirtualMachine.Version` command and matches `JVM version` in the reply. Its
default port is 5005; give it the target as `host:port` so the published port
is used. It is an `info` severity detection template, the only upstream one
for this exposure.

## Building / running notes
The agent allows one debugger at a time and listens again after a detach, so
run scanners one at a time against port 8000. To refresh the pinned digest:
`docker buildx imagetools inspect tomcat:9.0.125-jdk17-temurin-noble`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
