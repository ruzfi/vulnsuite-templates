# Apache Zeppelin 0.12.0 installed from the upstream "netinst" binary
# distribution on archive.apache.org and run in the foreground
# (bin/zeppelin.sh) as the unprivileged user zeppelin.
#
# The distribution is unpacked as shipped. The files in conf/ of this build
# context are copied over its conf/ directory: the vulnerable state ships only
# zeppelin-env.sh (bind address 0.0.0.0 instead of the 127.0.0.1 default, the
# same setting the official image applies), the patched state overlays
# shiro.ini and zeppelin-site.xml on top. Nothing else differs between the
# two images.
#
# Both stages use the same digest-pinned, multi-arch eclipse-temurin:11-jre
# image (it already carries curl, which the download and the probe use, so no
# packages are installed). The tarball is checked against SHA256SUMS (the sum
# of the archive.apache.org file, which also matches the .sha512 file Apache
# publishes next to it).

FROM eclipse-temurin:11-jre-jammy@sha256:89de345dad2c8d1049b3239536789c510dc0477fb021a4dd78c4a83202b604bb AS fetch
WORKDIR /src
COPY SHA256SUMS ./
RUN set -eux; \
    f="zeppelin-0.12.0-bin-netinst.tgz"; \
    curl -fsSL --retry 5 -o "$f" "https://archive.apache.org/dist/zeppelin/zeppelin-0.12.0/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    tar xzf "$f"; \
    mv zeppelin-0.12.0-bin-netinst /opt/zeppelin

FROM eclipse-temurin:11-jre-jammy@sha256:89de345dad2c8d1049b3239536789c510dc0477fb021a4dd78c4a83202b604bb
RUN groupadd -g 1000 zeppelin && useradd -u 1000 -g 1000 -d /opt/zeppelin -s /bin/bash zeppelin
COPY --from=fetch --chown=1000:1000 /opt/zeppelin /opt/zeppelin
COPY --chown=1000:1000 conf/ /opt/zeppelin/conf/
COPY vs-zeppelin-probe /usr/local/bin/vs-zeppelin-probe
RUN chmod 0755 /usr/local/bin/vs-zeppelin-probe
ENV ZEPPELIN_HOME=/opt/zeppelin
USER 1000:1000
WORKDIR /opt/zeppelin
EXPOSE 8080
CMD ["bin/zeppelin.sh"]
