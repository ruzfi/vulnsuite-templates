# rsync from the Debian 13 package, run as a standalone daemon on port 873
# with one module, "backup". ./rsyncd.conf selects the state: the file in this
# context exports the module with no authentication (the misconfiguration);
# the patched state overlays a copy that adds "auth users" and "secrets file".
# Nothing else differs between the two images.
#
# The base is pinned by digest and the package comes from snapshot.debian.org
# at a fixed timestamp, so the rsync build cannot drift; apt still verifies the
# signed Release files.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends rsync \
 && rm -rf /var/lib/apt/lists/*
COPY rsyncd.secrets /etc/rsyncd.secrets
COPY vs-rsync-probe.sh /usr/local/bin/vs-rsync-probe
COPY rsyncd.conf /etc/rsyncd.conf
RUN set -eux; \
    chmod 0600 /etc/rsyncd.secrets; \
    chmod 0644 /etc/rsyncd.conf; \
    chmod 0755 /usr/local/bin/vs-rsync-probe; \
    mkdir -p /srv/rsync/backup; \
    printf 'vs-canary-5d1c8e2a backup module content\n' > /srv/rsync/backup/vs-canary.txt; \
    chown -R nobody:nogroup /srv/rsync/backup
EXPOSE 873
CMD ["rsync", "--daemon", "--no-detach", "--log-file=/dev/stdout", "--config=/etc/rsyncd.conf"]
