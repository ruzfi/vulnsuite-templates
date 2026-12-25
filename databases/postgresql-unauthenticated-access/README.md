# postgresql-unauthenticated-access

> Config-axis target: the same official `postgres` image in both states. The
> vulnerable state sets `POSTGRES_HOST_AUTH_METHOD=trust`; the patched state
> is the image default, a password and `scram-sha-256`.

## Design
Not a version bug. `trust` in `pg_hba.conf` tells the server to accept any
client that matches the rule as whatever database user it names, with no
password. The official image writes its last `pg_hba.conf` line from
`POSTGRES_HOST_AUTH_METHOD`, and it listens on every interface, so a container
started that way serves the `postgres` superuser to anyone who can reach 5432.

- vulnerable: `POSTGRES_HOST_AUTH_METHOD=trust`. The entrypoint initialises
  the cluster without a superuser password and appends `host all all all
  trust`.
- patched: `POSTGRES_PASSWORD` is set and the auth method is left at the
  image default, so the entrypoint appends `host all all all scram-sha-256`.
  The listen address, the port and the data are the same, so the only
  difference is that a remote client has to authenticate. The password is a
  long random string that is not in any scanner wordlist.

Both states overlay `files/common/vs-seed.sql` into
`/docker-entrypoint-initdb.d/`, which the entrypoint runs once against the
empty data directory. It creates the `vsdemo` database with one canary row in
`canary`, so there is real data to read in both states. The server runs as
the `postgres` operating system user, as it does in a stock deployment.

The image's `pg_hba.conf` always trusts the local socket and loopback
(`local all all trust`, `host all all 127.0.0.1/32 trust`) in both states.
That is not the finding, so no probe goes through the socket or `localhost`.

## Verification
Each state has a `net` probe and an `exec` probe.

The `net` probe sends a protocol 3.0 StartupMessage for user `postgres` and
database `vsdemo` and nothing else that could authenticate it.

| step | vulnerable (`trust`) | patched (`scram-sha-256`) |
| --- | --- | --- |
| StartupMessage | AuthenticationOk (`R`, length 8, code 0), then the ParameterStatus block with `is_superuser` = `on` and `server_version` 17.12, then ReadyForQuery | AuthenticationSASL (`R`, code 10) offering `SCRAM-SHA-256` and nothing after it |
| simple Query for the canary row on the same connection | a DataRow with the canary token, `SELECT 1`, ReadyForQuery | (not sent, the session is not authenticated) |

The `exec` probe runs `files/common/vs-pg-probe` with the image's own `psql`
against the container's non-loopback address, so the `host all all all` rule
decides, the same as for a remote client. `psql` runs with `-w` and with the
`PG*` password sources cleared.

| step | vulnerable | patched |
| --- | --- | --- |
| connect as `postgres` without a password | `user=postgres super=on` | refused, `no password supplied` (the server asked for one) |
| read the matching rule from `pg_hba_file_rules` | `host all all trust` | (not reached) |
| read `vsdemo.canary` | the canary token | (not reached) |
| `COPY ... FROM PROGRAM 'expr 1330 + 7; id -un'` | `1337:postgres` | (not reached) |
| connect with a wrong password | (skipped, no password exists) | refused, `password authentication failed for user "postgres"` |
| connect with the configured password (control) | (skipped) | `user=postgres super=on`, rule `host all all scram-sha-256`, the canary token |

The vulnerable probe shows what the finding means: a superuser session with
no credentials, stored data, and a command run by the server's operating
system user. The command only prints a computed number and the account name
into a temporary table that disappears with the session; nothing is written
to disk and the seeded canary is only read.

The patched assertions are positive: the server's own SASL request at the
wire level, its own authentication failure for a wrong password, and then the
same reads answered for the right password. That control shows the server is
up, holds the same data and is fully working, so the refusal is
authentication and not a dead or filtered port.

The startup and query messages fit a `net` probe because every byte in them
is below 0x80. The SCRAM exchange needs computed proofs, so the credentialed
control is in the `exec` probe.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:unauth-psql` fires on the vulnerable state (3/3) and stays silent
  on the patched one (0/3). It sends a startup message and the `\l` catalogue
  query and looks for the column names of the answer.
- `nuclei:pgsql-empty-password` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It logs in as `postgres` with an empty
  password.
- `nuclei:postgres-default-logins` and `nuclei:pgsql-default-db` also fire on
  the vulnerable state only (3/3 and 0/3), for every password they try,
  because `trust` does not look at the password at all. They are not listed
  in `detected_by`: there is no default or guessable credential here.
- `nuclei:psql-user-enum` (low) fires on the vulnerable state only (3/3 and
  0/3) and is not listed for the same reason: it is a side effect of the
  open session, not the finding.
- `nuclei:pgsql-detect` (info) fires on both states (3/3 each) and is not
  listed: it only says a PostgreSQL server is there.
- `nuclei:CVE-2019-9193`, `nuclei:pgsql-extensions-rce` and the other
  `javascript/enumeration/pgsql` templates are silent on both states (0/3
  each).

## Building / running notes
The base is the official multi-arch `postgres` image pinned by its index
digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. The first start initialises the data directory on a
socket-only temporary server and then restarts, so port 5432 opens only once
the seed has run. To refresh the digest:

```bash
docker buildx imagetools inspect postgres:17.12
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
