# samba-anonymous-share-access

> Config-axis target: one image with the Debian samba package; the states
> differ only by the `map to guest` and `guest ok` lines of `smb.conf`.

## Design
`src/` installs the distro `samba` package on a digest-pinned Debian base
(packages from a fixed snapshot.debian.org timestamp) and runs `smbd` as a
stand-alone file server on port 445. One share, `[vs-share]` at
`/srv/vs-share`, holds a canary file, `vs-canary.txt`. The share is writable
(`read only = no`) in both states, and the directory is world-writable with
the sticky bit, so whoever the server lets in may add files.

| state | `[global]` | `[vs-share]` |
| --- | --- | --- |
| vulnerable | `map to guest = Bad User` | `guest ok = yes` |
| patched | `map to guest = Never` | `guest ok = no` |

The patched state overlays `files/patched/smb.conf` onto the build context;
the two files differ in those two lines. `map to guest = Bad User` turns a
login with an unknown user name into a guest session, and `guest ok = yes`
lets a guest (or anonymous) session use the share, so the two together are
what opens the share to everyone. One account (`vsuser`, a fake test
credential) exists in the password database of both images, so the patched
state can show that the same share still serves an authenticated user.

Everything else is the package default. That includes anonymous (null)
sessions on `IPC$`: both states let a client with no credentials enumerate
the share names, so a share listing alone does not tell the states apart.
Access to the share's files does.

## Verification
Three probes per state. Each runs `src/vs-smb-probe.sh`, which drives the
stock `smbclient` against `127.0.0.1:445` like any remote client: enumerate
the shares, list `vs-share`, read the canary, then write a small file, read
it back and delete it.

| probe | vulnerable | patched |
| --- | --- | --- |
| `exec vs-smb-probe` (no credentials, an anonymous session) | shares enumerated, list, read and write all succeed | shares enumerated, then list, read and write are refused with `NT_STATUS_ACCESS_DENIED` |
| `exec vs-smb-probe guest` (unknown user name, empty password) | the same list, read and write succeed (mapped to guest) | every step is refused with `NT_STATUS_LOGON_FAILURE` |
| `exec VS_SMB_PASSWORD=... vs-smb-probe vsuser` (control) | the same list, read and write succeed | the same list, read and write succeed |

The read asserts the canary's content, and the write asserts that the bytes
read back are the bytes sent. The patched assertions are positive (the
server's own status codes, plus a working authenticated control), so a server
that failed to start or stopped serving the share cannot pass them. The only
thing written is the probe's own file (`vs-probe-<pid>.txt`), which it removes
again; the canary is never touched.

## Detection
Run three times against each state on 2026-12-25 with nuclei v3.11.1 and
nmap 7.993, against the published port:

| scanner | vulnerable | patched |
| --- | --- | --- |
| `nuclei:smb-shares` (`javascript/misconfiguration/smb/smb-shares.yaml`) | match 3/3 | no match 0/3 |
| `nuclei:smb-anonymous-access` (`javascript/misconfiguration/smb/smb-anonymous-access.yaml`) | no match 0/3 | no match 0/3 |
| `nmap --script smb-enum-shares` | no output 0/3 | no output 0/3 |

`smb-shares` tries a short list of user names and passwords and reports the
shares once a login works. On the vulnerable state `administrator` with an
empty password is an unknown user, so it is mapped to guest and the listing
(`IPC$`, `vs-share`) comes back. The patched state answers every pair with a
logon failure. The template proves a guest login and a share listing, not a
read or a write.

`smb-anonymous-access` is silent on both states. It logs in with a user name
and password of one space each, and the engine's SMB client refuses that
before sending anything (`Anonymous account is not supported yet. Use guest
account instead`), so the template cannot match any server. A copy that logs
in as `guest` with an empty password matches the vulnerable state 3/3 and
stays silent on the patched state 0/3.

`smb-enum-shares` speaks SMB1 only, and the samba package's default minimum
protocol is SMB2 (`Couldn't negotiate a SMBv1 connection`), so it reports
nothing. SMB1 is left off: turning it on in both states would add a second
weakness just to suit one script. For reference, against throwaway copies of
both states with `server min protocol = NT1` the script reports `vs-share`
with `Anonymous access: READ/WRITE` on the vulnerable state and
`Anonymous access: <none>` on the patched one.

Both nuclei templates name port 445 but keep a non-standard port given in
the input.

## Building / running notes
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- NetBIOS is off (`disable netbios = yes`, `smb ports = 445`), so port 445 is
  the only listener.
- `smbd` logs to `/var/log/samba/log.smbd` inside the container.
- To move to a newer samba package, bump the base digest and the snapshot
  timestamp in `src/Dockerfile` together.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
