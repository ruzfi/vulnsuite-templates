FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends aria2=1.37.0+debian-3 python3 \
 && rm -rf /var/lib/apt/lists/*
COPY vs-aria2-probe.py /usr/local/bin/vs-aria2-probe
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-aria2-probe; \
    useradd --create-home --uid 1000 --shell /usr/sbin/nologin aria2; \
    mkdir -p /srv/downloads; \
    chown aria2:aria2 /srv/downloads
USER aria2
WORKDIR /srv/downloads
EXPOSE 6800
CMD ["aria2c", "--no-conf", "--enable-rpc", "--rpc-listen-port=6800", "--dir=/srv/downloads"]
