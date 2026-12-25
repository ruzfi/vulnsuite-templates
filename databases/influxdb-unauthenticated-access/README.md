# influxdb-unauthenticated-access

> Config-axis target: the same official `influxdb` 1.8 image in both states,
> toggled by `INFLUXDB_HTTP_AUTH_ENABLED` and the admin account that goes
> with it.

## Design
Not a version bug. InfluxDB 1.x ships with `[http] auth-enabled = false`, and
the official image listens on every interface, so a container started with no
settings answers any client on 8086 as an administrator: `/query` runs any
InfluxQL statement (including user management) and `/write` accepts points.

- `vulnerable` is the image exactly as published, with no environment set.
- `patched` sets `INFLUXDB_HTTP_AUTH_ENABLED=true` plus `INFLUXDB_ADMIN_USER`
  and `INFLUXDB_ADMIN_PASSWORD` (`admin` / a long random fake password that is
  in no scanner wordlist). The image's own init script creates that admin
  before the server accepts outside connections. The account is part of the
  fix, not an extra: with authentication on and no user at all, InfluxDB lets
  the first client create the admin without credentials.

The image, the listen address, the port and the stored data are the same in
both states. A `seed` step runs `files/common/vs-seed.sh` with the image's
own `influx` CLI over loopback (with the admin account on the patched state):
it creates the database `vsdemo` and writes one point to the measurement
`canary` at a fixed timestamp.

This target is separate from `influxdb-1.7.5-cve-2019-20933`. That one keeps
authentication on in both states and differs by the release; this one keeps
the release and differs by whether authentication is on.

## Verification
All probes are HTTP requests to 8086 from outside the container.

| request | vulnerable (auth off) | patched (auth on) |
| --- | --- | --- |
| `GET /ping` (control) | 204, `X-Influxdb-Version: 1.8.10` | 204, same header |
| `GET /query?q=SHOW DATABASES` | 200, the list with `vsdemo` | 401 `unable to parse authentication credentials`, `WWW-Authenticate: Basic realm="InfluxDB"` |
| `GET /query?db=vsdemo&q=SELECT token FROM canary` | 200, the canary token | 401, no token |
| `POST /query?q=CREATE DATABASE vsprobe` | 200 | 401 |
| `POST /write` one point | 204 (into `vsprobe`) | 401 (aimed at `vsdemo`) |
| `SELECT value FROM probe`, `DROP DATABASE vsprobe` | `1337`, 200 | (see control) |
| `POST /query?q=CREATE USER vsprobe ... WITH ALL PRIVILEGES` | 200 | 401 |
| `SHOW USERS`, `DROP USER vsprobe`, `SHOW USERS`, `SHOW DATABASES` | `["vsprobe",true]`, 200, no user, no `vsprobe` | (see control) |
| canary query with `admin` and a wrong password (control) | (not sent) | 401 `authorization failed` |
| `SHOW DATABASES`, canary query, `SHOW MEASUREMENTS`, `SHOW USERS` with the password (control) | (not sent) | 200: `vsdemo` and no `vsprobe`, the token, only `canary`, only `["admin",true]` |

The vulnerable probes show what the finding means: the stored data is
readable, new data can be written, and an account with all privileges can be
created, all without credentials. The writes are one probe database and one
probe user, both dropped again in the same run, and the last two probes show
they are gone; the seeded canary is only read.

The patched assertions are positive: InfluxDB's own 401 body and Basic
challenge for each unauthenticated request, a different 401 body for a wrong
password, and then the same reads answered with the password. That control
shows the server is up and holds the same data, so the refusal is the
authentication and not a dead or filtered port. `SHOW MEASUREMENTS` listing
only `canary`, the database list without `vsprobe` and the user list with
only `admin` show that none of the refused requests landed.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:CVE-2019-20933` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). As published, the template sends
  `GET /query?db=db&q=SHOW%20DATABASES` with no credentials and matches a 200
  whose body holds `"results":` and `"name":"databases"`. That is a check for
  authentication being off, which is this target's flaw, reported under the
  id and severity of a different issue; the patched server answers the
  request with 401. A revision of the template that forges a token and
  requires a 401 for the bare request would no longer fire here.
- `nuclei:influxdb-version-detect` (info) fires on both states (3/3 each): it
  reads the `X-Influxdb-Version` response header, which the server sends with
  or without authentication, so it does not tell the states apart and is not
  listed in `detected_by`.
- `nuclei:influxdb-panel` is silent on both states (0/3 each): it looks for
  the admin interface that was removed before this release.

## Building / running notes
The base is the official multi-arch `influxdb` image (amd64, arm64 and
arm/v7) pinned by its index digest. Nothing is built beyond the overlay
layer. On the patched state the image's init script first launches a
temporary `influxd` bound to localhost, creates the admin user and restarts
the server, so `/ping` answers from outside only once the user exists. To
refresh the digest:

```bash
docker buildx imagetools inspect influxdb:1.8.10
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
