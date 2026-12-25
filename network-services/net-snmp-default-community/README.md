# net-snmp-default-community

> Config-axis target: one image with the Debian `snmpd` package; the states
> differ only by the access lines of `snmpd.conf`.

## Design
`src/` installs the distro `snmpd` and `snmp` packages (net-snmp
5.9.4+dfsg-2+deb13u1) on a digest-pinned Debian base, with packages from a
fixed snapshot.debian.org timestamp, and starts snmpd with the arguments of
the package's systemd unit (it drops to the `Debian-snmp` user). The
configuration is the package's own `snmpd.conf` reduced to its active lines,
with the listener moved from loopback to all interfaces.

| state | access lines in `/etc/snmp/snmpd.conf` |
| --- | --- |
| vulnerable | `rocommunity public default` and `rwcommunity private default` |
| patched | `rwuser vsmonitor authpriv`, no community line |

The patched state overlays `files/patched/snmpd.conf` onto the build context.
The SNMPv3 user (`createUser vsmonitor SHA-256 ... AES ...` in
`/var/lib/snmp/snmpd.conf`, fake credentials) is created in both images and
simply has no access until `rwuser` names it, so the two files differ by the
access lines and nothing else.

Without any community line snmpd has no SNMPv1/v2c security name at all: it
counts each such request in `snmpInBadCommunityNames` and drops it without an
answer, for every community string. The patched user keeps read and write
access on purpose, so the patched state proves that authorised management
still works while the default communities do nothing.

## Verification
All probes run inside the container with the stock net-snmp client tools
against 127.0.0.1 and are benign (one read, and one marker write that is
restored).

| probe | vulnerable | patched |
| --- | --- | --- |
| `exec vs-snmp-probe`: get `sysContact.0` with `public` (v1 and v2c over UDP, v2c over TCP), then set `sysName.0` to a per-run marker with `private`, read it back and restore the old value | the three reads return `Me <me@example.org>`; the write is read back as the marker and restored | all four requests get no response |
| `exec VS_SNMP_USER=... vs-snmp-probe v3` (control, patched only) | | the same read and write succeed as the SNMPv3 authPriv user, and snmpd's own `snmpInBadCommunityNames` counter rises by exactly 1 while one `public` request is sent |

"No response" alone would also be what a dead daemon gives, so the patched
state carries the control: the same daemon answers the authenticated user
and reports, through its own counter, that it received the `public` request
and rejected it.

## Detection
`detection: scanner`, with one restriction on how the target is reached.
`snmpv1-community-detect-string` was run three times against each state
(2026-12-25, nuclei v3.11.1):

| target address | vulnerable | patched |
| --- | --- | --- |
| container IP on the target network (`run`, default `internal` exposure) | 3/3 | 0/3 |

The template sends one `public` request to UDP 161 of the host it is given
and matches the response header. The contract has no UDP port type and
`-expose host` publishes TCP ports only, so through a host mapping the
datagram never reaches snmpd and the template cannot fire: scan the container
IP (or use `-expose macvlan`). `snmpv3-detect`, a service check, fired on
both states (3/3 on patched in the same session as the silent runs above,
which shows the patched daemon was reachable) and is not a `detected_by`
candidate.

## Building / running notes
- SNMP is a UDP service. The contract must declare a TCP port, so snmpd also
  listens on `tcp:161` (net-snmp's native SNMP over TCP transport, the same
  agent and the same access rules); that port carries the healthcheck and is
  what `-expose host` publishes. `161/udp` is reachable on the target network.
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- snmpd binds port 161 as root and then switches to `Debian-snmp`; the
  capabilities it needs are in Docker's default set.
- To move to a newer net-snmp package, bump the base digest, the snapshot
  timestamp and the two package versions in `src/Dockerfile` together.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
