# Xvfb and x11vnc from the Debian 13 packages: a headless X display exported
# over VNC on port 5900. ./x11vncrc selects the state: the file in this context
# names no password file, so x11vnc offers RFB security type 1 (None); the
# patched state overlays a copy that adds "rfbauth", so only type 2 (VNC
# Authentication) is offered. Nothing else differs between the two images.
#
# The base is pinned by digest and the packages come from snapshot.debian.org
# at a fixed timestamp, so the builds cannot drift; apt still verifies the
# signed Release files. python3, openssl (with its legacy provider, for the
# DES step of VNC Authentication) and xdotool are only there for vs-vnc-probe.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends \
      xvfb x11vnc python3 openssl openssl-provider-legacy xdotool \
 && rm -rf /var/lib/apt/lists/*
COPY vs-vnc-start.sh /usr/local/bin/vs-vnc-start
COPY vs-vnc-probe.py /usr/local/bin/vs-vnc-probe
COPY x11vncrc /etc/x11vnc/x11vncrc
RUN set -eux; \
    useradd --create-home --uid 1000 --shell /bin/sh desktop; \
    x11vnc -storepasswd vsVnc7c4 /etc/x11vnc/passwd; \
    chown desktop:desktop /etc/x11vnc/passwd; \
    chmod 0600 /etc/x11vnc/passwd; \
    chmod 0644 /etc/x11vnc/x11vncrc; \
    chmod 0755 /usr/local/bin/vs-vnc-start /usr/local/bin/vs-vnc-probe; \
    mkdir -p /tmp/.X11-unix; \
    chmod 1777 /tmp/.X11-unix
USER desktop
ENV HOME=/home/desktop DISPLAY=:0
EXPOSE 5900
CMD ["vs-vnc-start"]
