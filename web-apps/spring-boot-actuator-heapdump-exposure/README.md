# spring-boot-actuator-heapdump-exposure

> Config-axis target: the same image in both states, differing only by
> `MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE`. It shares that toggle with
> `spring-boot-actuator-env-exposure` and shows the heap dump endpoint instead.

## Design
A stock Spring Boot 2.7 web app with Actuator and no Spring Security. It reads
a database password and an API key from its configuration and keeps them in
memory; `GET /` only reports that both are loaded and never returns them.

The vulnerable state lists `heapdump` next to `health` in the web exposure, so
`/actuator/heapdump` answers anonymous requests with an HPROF dump of the whole
heap. Patched is the Spring Boot default: only `health` is exposed and the
heapdump route does not exist. The fix for this class is the exposure
configuration, not a version bump. `/actuator/health` is exposed in both states
and is the readiness check.

## Verification
`vs-heapdump-probe.sh` runs inside the container, downloads
`/actuator/heapdump` over HTTP without credentials, and prints the status, an
HPROF magic check and how often each secret occurs in the body. It only reads,
and deletes the download afterwards.

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /` | `200`, `credentials loaded: 2`, no secret in the body | same |
| `GET /actuator/health` | readiness check | `200`, `"status":"UP"` |
| `GET /actuator/heapdump` | `200`, HPROF, both secrets found in the dump | `404`, no HPROF, no secret |

The JVM is Java 17 with compact strings (the default), so the ASCII secrets sit
in the dump as single-byte arrays and a plain byte search finds them. With
`-XX:-CompactStrings`, or on Java 8, they would be UTF-16 and the search would
have to match two bytes per character.

## Detection
`detection: custom-only`. The published nuclei template `springboot-heapdump`
(`http/misconfiguration/springboot/springboot-heapdump.yaml`) was run three
times against each state with Nuclei v3.11.1 on 2026-12-25 and stayed silent on
both (0/3 vulnerable, 0/3 patched). It does request `/actuator/heapdump` and
receives the dump, but its matchers read `body_1` and `body_2`, and with a
payload list those numbered variables are not filled in this Nuclei version, so
no matcher can be true. A copy whose matchers read `body` and require a 200
that starts with the `JAVA PROFILE` magic fired 3/3 on vulnerable and 0/3 on
patched.

## Building / running notes
Built from `src/` on digest-pinned, multi-arch Maven and Temurin 17 images;
Maven resolves Spring Boot 2.7.18 from Maven Central with strict checksums. The
JVM runs with `-Xmx64m`, which keeps the dump at roughly 30 MB.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
