# vnc-unauthenticated-access

> Config-axis target: one image with the Debian Xvfb and x11vnc packages; the
> states differ only by one line of the x11vnc options file.

## Design
`build/` installs the distro `xvfb` and `x11vnc` packages on a digest-pinned
Debian base (packages from a fixed snapshot.debian.org timestamp).
`vs-vnc-start` starts a headless X display (`Xvfb :0`, 1024x768x24) and then
runs `x11vnc -rc /etc/x11vnc/x11vncrc` in the foreground on port 5900. Both
processes run as the unprivileged user `desktop`, so the session a VNC client
lands in is an ordinary user's desktop.

| state | `/etc/x11vnc/x11vncrc` |
| --- | --- |
| vulnerable | `display`, `rfbport`, `forever`, `shared`, `noxdamage`, `desktop`; no password option |
| patched | the same, plus `rfbauth /etc/x11vnc/passwd` |

The patched state overlays `files/patched/x11vncrc` onto the build context.
The password file (mode 0600, a fake credential written with
`x11vnc -storepasswd`) is in both images and is simply unused until the
options file names it. With no password option x11vnc offers RFB security
type 1 (None) and nothing else; with `rfbauth` it offers type 2 (VNC
Authentication) and nothing else.

## Verification
Both probes are benign: they read the desktop name and a 16x16 pixel region
and move the pointer. No key or button event is sent.

| probe | vulnerable | patched |
| --- | --- | --- |
| `net` on 5900: read the server's `RFB 003.008` greeting, answer with the same version, read the security types | the list is one entry, type 1; choosing it returns SecurityResult 0 and a ClientInit is answered with a ServerInit for a 1024x768 desktop named `vs-desktop-4e9a17c2` | the list is one entry, type 2; choosing it returns a challenge, and an all-zero response gets SecurityResult 1 (failed) and no desktop name |
| `exec vs-vnc-probe` (RFB 3.8 client on 127.0.0.1:5900 that asks for type 1 whatever was offered) | type None accepted, desktop name read, a raw 16x16 framebuffer region read, and a pointer event to a random position that `xdotool getmouselocation` then reports from the X server | the server offers only VncAuth and closes the connection when type 1 is requested |
| `exec vs-vnc-probe vsVnc7c4` (control, patched only) | | the same desktop, framebuffer and pointer sequence succeeds after VNC Authentication with the password |

The patched assertions are positive (the server's own type list, its challenge
and its failure result, plus a working authenticated control), so a server
that failed to start or a desktop that stopped working cannot pass them. The
pointer check is made against the X server, not against anything the VNC
server says, so it shows that the client's input reached the session.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:unauth-vnc-server-detect` fires on the vulnerable state (3/3) and
  stays silent on the patched one (0/3). It connects with the nuclei VNC
  client and an arbitrary password and reports a completed handshake, which
  only a server offering type None gives it.
- `vnc-default-login` also fires on the vulnerable state, once for every
  password in its list, because a server with no authentication accepts any
  of them. It is silent on the patched state (the password here is not in its
  list). It is not listed in `detected_by`: what it reports on this target is
  a side effect of the missing authentication, not a default password.
- `vnc-service-detect` reported nothing on either state.

The template takes the port from the target, so it also works against the
published host port.

## Building / running notes
- Multi-arch: the base image is a manifest list and nothing in the build is
  architecture-specific.
- x11vnc runs with `forever` and `shared`, so the health check, the probes and
  a scanner can connect one after another or at the same time.
- `python3`, `openssl` with `openssl-provider-legacy` (single DES for the VNC
  Authentication response) and `xdotool` are in the image only for
  `vs-vnc-probe`.
- snapshot.debian.org sometimes refuses connections under load; a failed
  package download during the build is fixed by running it again.
- To move to newer packages, bump the base digest and the snapshot timestamp
  in `build/Dockerfile` together.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
