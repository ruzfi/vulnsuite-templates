# GoTTY 1.11.0 (the maintained sorenisanerd/gotty fork), installed from the
# upstream release binary for the build architecture and checked against
# SHA256SUMS, which carries the two lines of the release's own SHA256SUMS
# file for linux_amd64 and linux_arm64.
#
# Both stages use the same digest-pinned debian:trixie-slim. The build stage
# takes curl from snapshot.debian.org at a fixed timestamp; the final stage
# installs no package: bash (the shared command) and perl-base (the verify
# probe) are part of the base image.
#
# The state is chosen by the command line in contract.yaml, not here.

FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2 AS fetch
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /fetch
COPY SHA256SUMS ./
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in amd64|arm64) ;; *) echo "unsupported architecture: $arch" >&2; exit 1 ;; esac; \
    f="gotty_v1.11.0_linux_${arch}.tar.gz"; \
    curl -fsSL --retry 5 -O "https://github.com/sorenisanerd/gotty/releases/download/v1.11.0/$f"; \
    grep " $f\$" SHA256SUMS > sums; \
    test "$(wc -l < sums)" -eq 1; \
    sha256sum -c sums; \
    tar xzf "$f"; \
    test -f gotty; \
    chmod 0755 gotty

FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
COPY --from=fetch /fetch/gotty /usr/local/bin/gotty
COPY vs-gotty-probe /usr/local/bin/vs-gotty-probe
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-gotty-probe; \
    gotty --version | grep -F '1.11.0'; \
    perl -MIO::Socket::INET -MIO::Select -e 1
ENV TERM=xterm
EXPOSE 8080
CMD ["gotty", "-w", "bash"]
