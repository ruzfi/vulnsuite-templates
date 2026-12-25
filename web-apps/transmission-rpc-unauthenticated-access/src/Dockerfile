FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends transmission-daemon=4.1.0~beta2+dfsg-3+deb13u2 python3 \
 && rm -rf /var/lib/apt/lists/*
COPY vs-transmission-start.sh /usr/local/bin/vs-transmission-start
COPY vs-transmission-probe.py /usr/local/bin/vs-transmission-probe
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-transmission-start /usr/local/bin/vs-transmission-probe; \
    mkdir -p /srv/downloads /var/lib/vs-transmission; \
    chown debian-transmission:debian-transmission /srv/downloads /var/lib/vs-transmission
USER debian-transmission
WORKDIR /srv/downloads
ENV TRANSMISSION_RPC_BIND=127.0.0.1 \
    TRANSMISSION_RPC_AUTH=off
EXPOSE 9091
CMD ["/usr/local/bin/vs-transmission-start"]
