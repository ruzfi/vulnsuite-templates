# openldap-anonymous-bind

> Config-axis target: one image with the Debian `slapd` package; the states
> differ only by two lines of the slapd configuration (`olcDisallows:
> bind_anon` and `olcRequires: authc`).

## Design
`src/` installs the distro `slapd` and `ldap-utils` packages (OpenLDAP
2.6.10+dfsg-1) on a digest-pinned Debian base, with packages from a fixed
snapshot.debian.org timestamp, and starts slapd on port 389 as the `openldap`
user. The configuration (`config.ldif`, loaded into `cn=config` with
`slapadd -n 0` at build time) is the package's own
`/usr/share/slapd/slapd.init.ldif` with its comments removed and the suffix
(`dc=example,dc=org`) and root password filled in. That template accepts
anonymous binds and gives the database these access rules:

```
to attrs=userPassword   by self write  by anonymous auth  by * none
to attrs=shadowLastChange  by self write  by * read
to *  by * read
```

So the vulnerable state is what the package sets up on install: everyone,
including a client with no credentials, reads every entry, and only
`userPassword` is held back.

| state | `config.ldif` |
| --- | --- |
| vulnerable | the package template as it is |
| patched | adds `olcDisallows: bind_anon` to `cn=config` and `olcRequires: authc` to the frontend database |

The patched state overlays `files/patched/config.ldif` onto the build
context; the two files differ in those two lines and the access rules are the
same. `olcDisallows: bind_anon` makes slapd answer an anonymous bind with
`inappropriateAuthentication (48)`. A client does not have to bind before it
searches, so that line alone leaves the tree readable;
`olcRequires: authc` closes that path (`unwillingToPerform (53)`,
"authentication required") and, set on the frontend, also covers the root
DSE.

`seed.ldif` (loaded with `slapadd -n 1`) is the same in both images: three
`inetOrgPerson` entries under `ou=people`, each with a mail address, a phone
number and an `employeeNumber` that carries a canary, plus one read account
under `ou=services` (`uid=vs-reader`, a fake test credential stored as an
SSHA hash) for the authenticated control.

## Verification
Three exec probes per state, all read-only searches against 127.0.0.1:389
inside the container.

| probe | vulnerable | patched |
| --- | --- | --- |
| `exec vs-ldap-probe` (stock `ldapsearch`, simple bind with empty DN and password, one-level search of `ou=people`) | the bind is accepted and the three entries come back with uid, mail and canary; no `userPassword` value | the bind is refused: `Inappropriate authentication (48)`, `anonymous bind disallowed` |
| `exec vs-ldap-nobind` (one raw LDAPv3 SearchRequest as the first operation of a connection, no bind at all) | `resultCode 0` and the same three entries | `resultCode 53 (authentication required)`, no entry |
| `exec VS_LDAP_PASSWORD=... vs-ldap-probe uid=vs-reader,...` (control) | the same three entries | the same three entries |

The proof is the disclosure of the entries, not of a credential: the probe
also asks for `userPassword` and asserts that none is returned, to the
anonymous client or to the read account. The patched assertions are positive (slapd's
own result codes and diagnostic messages, plus a working authenticated
search), so a server that failed to start or lost its data cannot pass them.
Nothing is written to the directory.

The raw request is sent from inside the container because a `net` probe
cannot carry it: every LDAP bind and search filter contains a context tag
byte above `0x7f`, and the contract's `send` string is written out as UTF-8.

## Detection
Run three times against each state on 2026-12-25 with nuclei v3.11.1 and
nmap (`-sV --script ldap-rootdse,ldap-search`), against the published port:

| scanner | vulnerable | patched |
| --- | --- | --- |
| `nuclei:ldap-anonymous-login-detect` (`javascript/misconfiguration/ldap/ldap-anonymous-login-detect.yaml`) | match 3/3 | no match 0/3 |
| `nmap --script ldap-search` | dumps the tree, the three person entries included, 3/3 | no output 0/3 |
| `nmap --script ldap-rootdse` | prints the root DSE (`namingContexts: dc=example,dc=org`) 3/3 | no output 0/3 |

nuclei binds with an empty DN and password and then reads directory metadata;
the patched state refuses the bind. The nmap scripts search without
credentials and get `authentication required` on the patched state.
`ldap-rootdse` is a service information script and is silent on patched only
because `olcRequires` also covers the root DSE, so it is not listed in
`detected_by`. Both nmap scripts select the port by service name: on a
published host port other than 389 they need `-sV` to run at all.

## Building / running notes
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- `src/vs-init.sh` lowers the file descriptor limit before it starts slapd,
  which sizes its connection tables from that limit, and listens on
  `ldap:///` and `ldapi:///` like the package's service does.
- slapd binds port 389 as root and then switches to `openldap`; the
  capabilities it needs are in Docker's default set.
- The directory is built into the image, so every start has the same content.
- To move to a newer slapd package, bump the base digest, the snapshot
  timestamp and the two package versions in `src/Dockerfile` together, and
  compare `src/config.ldif` with the new `/usr/share/slapd/slapd.init.ldif`.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
