# alibaba-druid-monitor-exposure

> Config-axis target: one Spring Boot app on the Alibaba Druid connection pool,
> the same image in both states. The only difference is whether the Druid
> monitoring console has a login.

## Design
`src/` is a minimal Spring Boot app that uses `druid-spring-boot-starter` as
its JDBC pool over an in-memory H2 database. This is the Java library
`com.alibaba:druid`, not the Apache Druid data store. `GET /api/orders` runs
one query through the pool and keeps a visit counter in the HTTP session; it
is also the healthcheck, so the statement log, the session list and the URI
statistics are never empty by the time a probe runs.

`application.properties` carries the deployment that makes the console
reachable:

```properties
spring.datasource.druid.filters=stat
spring.datasource.druid.web-stat-filter.enabled=true
spring.datasource.druid.stat-view-servlet.enabled=true
spring.datasource.druid.stat-view-servlet.allow=
```

`stat-view-servlet.enabled=true` registers `StatViewServlet` at `/druid/*`.
The empty `allow` matters with this starter release: left unset, the starter
restricts the console to `127.0.0.1` and every remote request gets a
"Sorry, you are not permitted to view this page." page. An empty value is the
documented way to admit every address, and it is what a deployment sets when
the console is meant to be read from another machine.

- vulnerable: nothing else. No `login-username` and no `login-password`, so
  the servlet requires no session and serves every page and JSON endpoint to
  anyone.
- patched: `stat-view-servlet.login-username` and
  `stat-view-servlet.login-password` are set (through the environment
  variables `SPRING_DATASOURCE_DRUID_STATVIEWSERVLET_LOGINUSERNAME` and
  `..._LOGINPASSWORD`, Spring Boot's relaxed binding of the same two
  properties). The address allow-list stays open, so the login is the only
  thing that changed.

The JDBC URL, the database user and the query each carry a canary
(`vs_canary_db_7f3a91`, `vs_canary_user_5d20`, `vs-canary-sql-c41e`). The
query canary appears only in the statement that `/api/orders` executes, not in
the schema or seed data.

## Verification
Vulnerable, all without a session:

| request | proves |
| --- | --- |
| `GET /druid/datasource.json` | 200 with the canary JDBC URL and database user |
| `GET /druid/sql.json` | 200 with the full text of the query the endpoint ran, canary literal included |
| `GET /druid/websession.json` | 200 with a live 32-hex `SESSIONID` of another client |
| `GET /druid/weburi.json` | 200 with the `/api/orders` URI statistics |

Patched:

| probe | proves |
| --- | --- |
| the same four requests | 302 to `/druid/login.html`, none of the data in the body |
| `POST /druid/submitLogin` with a wrong password | 200 `error`: the login is enforced, not merely present |
| `exec`: log in with the configured account, then read `datasource.json` and `sql.json` with the session cookie | `success`, then the same canaries: the console still works for an authenticated user, so the refusals above are the login and not a broken or disabled servlet |

Everything is read-only. The probes never call `reset-all.json`.

## Detection
`nuclei:druid-monitor` (`http/misconfiguration/druid-monitor.yaml`) fired on
the vulnerable state 3 of 3 runs and stayed silent on the patched state 3 of 3
runs (nuclei v3.11.1, 2026-12-25). It requests `/druid/index.html` and needs a
200 with the console's index title; the patched state answers 302.

Three related templates were run alongside it and are not detectors for this
finding:

- `druid-panel` matches the login page `/druid/login.html`, which the servlet
  serves whether or not a login is configured. It fired on both states.
- `druid-default-login` tries `admin`/`admin`. The patched account is not the
  default one and the vulnerable state has no login at all, so it was silent on
  both.
- `druid-console-exposure` looks for the Apache Druid web console and was
  silent on both.

## Provenance
Druid, the starter, Spring Boot and H2 come from their upstream releases on
Maven Central. The app around them is written for this target and is the
ordinary shape of a Spring Boot service using the starter. The bases are the
official `maven` and `eclipse-temurin` images (multi-arch).

## Building / running notes
The build resolves dependencies from Maven Central with `--strict-checksums`
and then checks the SHA-256 of the `druid`, `druid-spring-boot-starter` and
`h2` jars packed into the application against `src/DRUID_SHA256`. It takes
about a minute and runs natively on amd64 and arm64. The app runs as the
unprivileged `druidapp` user.

To refresh the base digests:

```bash
docker buildx imagetools inspect maven:3.9.9-eclipse-temurin-17
docker buildx imagetools inspect eclipse-temurin:17.0.13_11-jre
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
