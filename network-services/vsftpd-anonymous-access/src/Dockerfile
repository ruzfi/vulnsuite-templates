# vsftpd from the Debian 13 package, run as a standalone listener on port 21.
# ./vsftpd.conf selects the state: the file in this context sets
# anonymous_enable=YES (the misconfiguration); the patched state overlays a
# copy that sets anonymous_enable=NO. Nothing else differs between the two
# images.
#
# The base is pinned by digest and the packages come from snapshot.debian.org
# at a fixed timestamp, so the vsftpd build cannot drift; apt still verifies
# the signed Release files. curl is installed only as the FTP client the exec
# verify probe drives.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends vsftpd curl \
 && rm -rf /var/lib/apt/lists/*
COPY vs-init.sh /usr/local/bin/vs-init
COPY vs-ftp-probe.sh /usr/local/bin/vs-ftp-probe
COPY vsftpd.conf /etc/vsftpd.conf
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-init /usr/local/bin/vs-ftp-probe; \
    chmod 0644 /etc/vsftpd.conf; \
    mkdir -p /var/run/vsftpd/empty /srv/ftp/pub; \
    printf 'vs-canary-9b3e7f14 ftp pub content\n' > /srv/ftp/pub/vs-canary.txt; \
    chown -R root:root /srv/ftp; \
    chmod 0755 /srv/ftp /srv/ftp/pub; \
    chmod 0644 /srv/ftp/pub/vs-canary.txt; \
    useradd -M -d /srv/ftp -s /bin/sh vsuser; \
    echo 'vsuser:vs-Ftp-4e82c1' | chpasswd
EXPOSE 21
CMD ["/usr/local/bin/vs-init"]
