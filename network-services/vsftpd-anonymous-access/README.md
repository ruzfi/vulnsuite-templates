# vsftpd-anonymous-access

> Config-axis target: one image with the Debian vsftpd package; the states
> differ only by the `anonymous_enable` line of `vsftpd.conf`.

## Design
`src/` installs the distro `vsftpd` package on a digest-pinned Debian base
(packages from a fixed snapshot.debian.org timestamp) and runs it as a
standalone listener on port 21. The FTP root `/srv/ftp` holds one canary file,
`pub/vs-canary.txt`. The server is read-only (`write_enable=NO`) and keeps its
usual hardening (root-owned, non-writable chroot, PAM login for local users),
so the only thing wrong with the vulnerable state is that anonymous logins are
accepted.

| state | `vsftpd.conf` |
| --- | --- |
| vulnerable | `anonymous_enable=YES` |
| patched | `anonymous_enable=NO` |

The patched state overlays `files/patched/vsftpd.conf` onto the build context;
the two files differ in that one line. `local_enable=YES` is set in both
states, and one local account (`vsuser`, a fake test credential, home and
chroot `/srv/ftp`) exists in both images, so the patched state can show that
the same file is still served to an authenticated user.

Both states answer `220 (vsFTPd 3.0.5)` and `331 Please specify the password.`
to `USER anonymous`, so the banner and the reply to `USER` do not tell them
apart; only the reply to `PASS` does.

## Verification
Three probes per state, all read-only (a login and a canary read).

| probe | vulnerable | patched |
| --- | --- | --- |
| `net` on 21: `USER anonymous`, `PASS <any>`, then `SIZE pub/vs-canary.txt` | `230`, then `213 35` (the canary's size) | `530 Login incorrect`, then `530 Please login with USER and PASS`, no `230` or `213` |
| `exec vs-ftp-probe` (stock curl FTP client, anonymous, against 127.0.0.1:21) | lists `pub/` and reads the canary content over a passive data connection | list and read are both refused with `Access denied: 530` |
| `exec VS_FTP_PASSWORD=... vs-ftp-probe vsuser` (control) | the same list and read succeed | the same list and read succeed |

The `net` probe proves the exposure on the control channel alone (`SIZE`
needs no data connection), and the exec probe proves an actual download.
The patched assertions are positive (the server's own `530` replies, plus a
working authenticated control), so a server that failed to start or stopped
serving files cannot pass them. Nothing is written to the target.

## Detection
Run three times against each state on 2026-12-25 with nuclei v3.11.1 and
nmap (`-sV --script ftp-anon`), against the published control port:

| scanner | vulnerable | patched |
| --- | --- | --- |
| `nuclei:ftp-anonymous-login` (`network/default-login/ftp-anonymous-login.yaml`) | match 3/3 | no match 0/3 |
| `nmap --script ftp-anon` | `Anonymous FTP login allowed (FTP code 230)` 3/3 | no output 0/3 |

Both scanners decide on the control channel. nuclei sends `USER anonymous`
and `PASS anonymous` and matches the `230 Login successful.` reply; the
patched state answers `530 Login incorrect.`. The nuclei template names port
21 but keeps a non-standard port given in the input.

## Building / running notes
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- Passive mode is pinned to ports 21100-21103 (`pasv_min_port`,
  `pasv_max_port`). Only port 21 is declared and published: with
  `-expose host` the published port is an unrelated host port and the `227`
  reply carries the container address, so a data connection (a directory
  listing, a download) works only from a client that reaches the container
  address directly. The verify probes that need one run inside the container.
  nmap's `ftp-anon` reports the login either way, but its directory listing
  needs the container address.
- `src/vs-init.sh` is PID 1 and starts vsftpd as its child, so the listener is
  never handed orphaned processes to reap.
- To move to a newer vsftpd package, bump the base digest and the snapshot
  timestamp in `src/Dockerfile` together.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
