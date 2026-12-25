FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends ca-certificates curl openssl \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp/nps-dist
COPY SHA256SUMS ./
RUN set -eux; \
    f="linux_$(dpkg --print-architecture)_server.tar.gz"; \
    curl -fsSL --retry 5 -o "$f" "https://github.com/ehang-io/nps/releases/download/v0.26.10/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    mkdir /opt/nps; \
    tar xzf "$f" -C /opt/nps --no-same-owner; \
    cd /; rm -rf /tmp/nps-dist

WORKDIR /opt/nps
COPY nps.conf clients.json tasks.json /opt/nps/conf/
COPY vs-nps-probe.sh /opt/vs/vs-nps-probe.sh
RUN set -eux; \
    useradd --system --uid 1000 --home-dir /opt/nps --shell /usr/sbin/nologin nps; \
    chmod 0644 conf/nps.conf conf/clients.json conf/tasks.json; \
    chmod 0755 /opt/vs/vs-nps-probe.sh; \
    chown -R nps:nps /opt/nps/conf
USER nps
EXPOSE 8080
CMD ["/opt/nps/nps"]
