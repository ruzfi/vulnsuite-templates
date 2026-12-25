# smbd from the Debian 13 samba package, serving one share on port 445.
# ./smb.conf selects the state: the file in this context maps unknown users to
# the guest account and lets guests use the share (the misconfiguration); the
# patched state overlays a copy with "map to guest = Never" and
# "guest ok = no". Nothing else differs between the two images.
#
# The base is pinned by digest and the packages come from snapshot.debian.org
# at a fixed timestamp, so the samba build cannot drift; apt still verifies
# the signed Release files. smbclient is installed only as the SMB client the
# exec verify probe drives.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends samba smbclient \
 && rm -rf /var/lib/apt/lists/*
COPY vs-smb-probe.sh /usr/local/bin/vs-smb-probe
COPY smb.conf /etc/samba/smb.conf
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-smb-probe; \
    chmod 0644 /etc/samba/smb.conf; \
    mkdir -p /srv/vs-share /var/log/samba /run/samba; \
    printf 'vs-canary-5c1d8a37 smb share content\n' > /srv/vs-share/vs-canary.txt; \
    chown root:root /srv/vs-share /srv/vs-share/vs-canary.txt; \
    chmod 1777 /srv/vs-share; \
    chmod 0644 /srv/vs-share/vs-canary.txt; \
    useradd -M -d /srv/vs-share -s /usr/sbin/nologin vsuser; \
    printf 'vs-Smb-7a39d2\nvs-Smb-7a39d2\n' | smbpasswd -c /etc/samba/smb.conf -s -a vsuser; \
    testparm -s /etc/samba/smb.conf >/dev/null; \
    smbd -V
EXPOSE 445
CMD ["/usr/sbin/smbd", "--foreground", "--no-process-group", "--configfile=/etc/samba/smb.conf"]
