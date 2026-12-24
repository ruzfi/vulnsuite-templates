# rsync-unauthenticated-module-access

> Config-axis target: one image with the Debian rsync package running as a
> daemon; the states differ only by two lines of `rsyncd.conf`.

## Design
`build/` installs the distro `rsync` package on a digest-pinned Debian base
(packages from a fixed snapshot.debian.org timestamp) and starts
`rsync --daemon` on port 873 with one module, `backup`, that holds a canary
file. The daemon keeps its usual hardening (`use chroot = yes`, transfers as
`nobody`), so the only thing wrong with the vulnerable state is the module
definition itself.

| state | `[backup]` module |
| --- | --- |
| vulnerable | `read only = no`, no `auth users`, no `secrets file` |
| patched | the same, plus `auth users = vsbackup` and `secrets file = /etc/rsyncd.secrets` |

The patched state overlays `files/patched/rsyncd.conf` onto the build context;
the secrets file (mode 0600, a fake credential) is in both images and is simply
unused until the module names it.

The fix is authentication only. `read only = no` is kept in the patched state
on purpose: a writable module is a legitimate setup for a backup target, and
switching it to read-only would be a second toggle that still leaves every
file readable by anyone. Keeping it lets the patched state prove that the
authenticated user can still do everything while the anonymous client can do
nothing. The module also stays listed (`list` is left at its default), so the
module name alone does not tell the states apart.

## Verification
Two probes per state, both benign (a canary read, and a marker file that is
written and removed again).

| probe | vulnerable | patched |
| --- | --- | --- |
| `net` on 873: read the daemon greeting, send `@RSYNCD: 31.0` and the module name `backup` | `@RSYNCD: OK` (the daemon goes straight to the transfer phase) | `@RSYNCD: AUTHREQD <challenge>`, no `@RSYNCD: OK` |
| `exec vs-rsync-probe` (stock rsync client, no credentials, against 127.0.0.1:873) | lists `backup`, reads the canary content, uploads a marker that is then found on disk owned by `nobody`, removes it again | lists `backup`, then read and write are both refused with `@ERROR: auth failed on module backup` |
| `exec RSYNC_PASSWORD=... vs-rsync-probe vsbackup` (control, patched only) | | the same list, read, write and remove sequence succeeds with the credentials |

The patched assertions are positive (the daemon's own challenge and its own
`auth failed` error, plus a working authenticated control), so a daemon that
failed to start or a module that stopped working cannot pass them.
`vs-rsync-probe` uses a per-run marker name and deletes only that one file
(`--delete` limited by an include filter), so the canary is never touched.

## Detection
`detection: custom-only`. The installed nuclei templates that speak rsync were
run three times against each state (2026-12-25, nuclei v3.11.1):

| template | vulnerable | patched |
| --- | --- | --- |
| `rsync-list-modules` | 3/3 | 3/3 |
| `rsync-version` | 3/3 | 3/3 |
| `rsyncd-service-detect` | 2/3 | 3/3 |

All three are service or enumeration checks: they report the daemon and the
module list, which are the same in both states, and none of them asks for the
module to see whether the daemon answers `@RSYNCD: OK` or `@RSYNCD: AUTHREQD`.
They fire on both states, so they cannot be used as `detected_by`. No public
template checks for anonymous access to a module.

## Building / running notes
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- The daemon needs `CAP_SYS_CHROOT`, `CAP_SETUID` and `CAP_SETGID` for
  `use chroot` and the switch to `nobody`; all three are in Docker's default
  capability set.
- To move to a newer rsync package, bump the base digest and the snapshot
  timestamp in `build/Dockerfile` together.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
