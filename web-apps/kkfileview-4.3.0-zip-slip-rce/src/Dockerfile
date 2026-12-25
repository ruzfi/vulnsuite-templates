# kkFileView built from the upstream source archive of a release tag and run
# the way upstream's own Dockerfile runs it: the Linux distribution tarball
# unpacked under /opt and started with java -jar as root, on Ubuntu 20.04
# with The Document Foundation's LibreOffice 7.5.3.2 packages under
# /opt/libreoffice7.5 (the release upstream's base image installs). Upstream
# takes an Oracle JRE 8 from its own site; the distribution's OpenJDK 8 is
# used here.
#
# The release is read from ./kkfileview-release: the vulnerable state ships
# 4.3.0, the patched state overlays 4.4.0. Nothing else differs between the
# two images.
#
# The source archive is checked against a SHA-256 and against the commit id
# git recorded in it. server/LibreOfficePortable (the Windows LibreOffice
# that only the Windows zip bundles) is not unpacked. The LibreOffice archive
# is checked against the SHA-256 The Document Foundation publishes next to
# it. Packages of the runtime stage come from snapshot.ubuntu.com at a fixed
# date. The snapshot only answers over HTTPS and the base image has no CA
# bundle yet, so apt skips the TLS peer check; it still verifies the archive
# signatures.
#
# The archive preview needs the native 7-Zip binding, which the release
# bundles for x86 only, so the image is linux/amd64.
#
# vs-kk-probe is the verify probe.

FROM maven:3.9.9-eclipse-temurin-8@sha256:4977e75de990c5923bffd540c03c76a91075d07bddd8a42d71126e752a2bd34d AS build
WORKDIR /src
COPY kkfileview-release ./
RUN set -eux; \
    . ./kkfileview-release; \
    case "$KK_VERSION" in 4.3.0|4.4.0) ;; *) echo "unexpected KK_VERSION: $KK_VERSION" >&2; exit 1 ;; esac; \
    curl -fsSL --retry 5 -o /tmp/kk.tar.gz "https://github.com/kekingcn/kkFileView/archive/refs/tags/v${KK_VERSION}.tar.gz"; \
    echo "${KK_SHA256}  /tmp/kk.tar.gz" | sha256sum -c -; \
    test "$(gzip -dc /tmp/kk.tar.gz | git get-tar-commit-id)" = "${KK_COMMIT}"; \
    tar -xzf /tmp/kk.tar.gz --strip-components=1 --exclude='kkFileView-*/server/LibreOfficePortable'; \
    rm /tmp/kk.tar.gz; \
    mvn -B -q -DskipTests package; \
    mkdir /dist; \
    tar -xzf "server/target/kkFileView-${KK_VERSION}.tar.gz" -C /dist; \
    test -f "/dist/kkFileView-${KK_VERSION}/bin/kkFileView-${KK_VERSION}.jar"

FROM ubuntu:20.04@sha256:c664f8f86ed5a386b0a340d981b8f81714e21a8b9c73f658c4bea56aa179d54a
ARG DEBIAN_FRONTEND=noninteractive
RUN set -eux; \
    printf '%s\n' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20261215T000000Z focal main universe' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20261215T000000Z focal-updates main universe' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20261215T000000Z focal-security main universe' \
      > /etc/apt/sources.list; \
    apt-get -o Acquire::Retries=5 -o Acquire::https::Verify-Peer=false update; \
    apt-get -o Acquire::Retries=5 -o Acquire::https::Verify-Peer=false install -y --no-install-recommends \
      ca-certificates curl openjdk-8-jre-headless python3 fontconfig fonts-dejavu-core \
      libxrender1 libxinerama1 libxt6 libxext6 libfreetype6 libcairo2 libcups2 libx11-xcb1 libnss3 \
      libdbus-1-3 libglib2.0-0 libsm6 libice6; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    f=LibreOffice_7.5.3.2_Linux_x86-64_deb.tar.gz; \
    cd /tmp; \
    curl -fsSL --retry 5 -O "https://downloadarchive.documentfoundation.org/libreoffice/old/7.5.3.2/deb/x86_64/$f"; \
    echo "f1d7159645f831e79e97f41fc3ccd81cefc18dd96de5424e994aa326e2d26760  $f" | sha256sum -c -; \
    tar -xzf "$f"; \
    dpkg -i LibreOffice_7.5.3.2_Linux_x86-64_deb/DEBS/*.deb; \
    rm -rf /tmp/LibreOffice_7.5.3.2_Linux_x86-64_deb "/tmp/$f"; \
    test -x /opt/libreoffice7.5/program/soffice.bin

ENV LANG=C.UTF-8 LC_ALL=C.UTF-8
COPY --from=build /dist/ /opt/
COPY kkfileview-release /opt/kkfileview-release
COPY entrypoint.sh /usr/local/bin/kkfileview-entrypoint.sh
COPY vs-kk-probe /usr/local/bin/vs-kk-probe
RUN chmod 0755 /usr/local/bin/kkfileview-entrypoint.sh /usr/local/bin/vs-kk-probe
EXPOSE 8012
ENTRYPOINT ["/usr/local/bin/kkfileview-entrypoint.sh"]
