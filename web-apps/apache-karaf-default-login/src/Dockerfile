# Apache Karaf 4.4.12 from the official multi-arch apache/karaf image, with
# the web console installed as a boot feature.
#
# The image's system repository does not carry the http and webconsole
# features' bundles, so Karaf would fetch them from Maven Central on first
# start. They are fetched here instead, from the release coordinates the
# feature descriptors name, and checked against SHA256SUMS (computed from the
# files Maven Central serves, after checking each against its published .sha1
# file). The container resolves everything from system/ and starts offline.
#
# users.properties is the realm file the web console and the SSH console
# authenticate against. The image's copy is kept as /opt/users.properties.dist
# so a verify probe can compare the two; the patched state overlays its own
# copy.

FROM apache/karaf:4.4.12@sha256:096d8fe5ac57cb5dbc33d2411a04e88d10d4705dbc0b08a685a571e77bc8fe02

COPY SHA256SUMS /tmp/SHA256SUMS
RUN set -eux; \
    cd /opt/apache-karaf/system; \
    while read -r sum f; do \
      mkdir -p "$(dirname "$f")"; \
      curl -fsSL --retry 8 --retry-all-errors --connect-timeout 20 -o "$f" "https://repo1.maven.org/maven2/$f"; \
    done < /tmp/SHA256SUMS; \
    sha256sum -c /tmp/SHA256SUMS; \
    rm /tmp/SHA256SUMS

WORKDIR /opt/apache-karaf
RUN set -eux; \
    cp etc/users.properties /opt/users.properties.dist; \
    sed -i 's|^    kar/4\.4\.12$|    kar/4.4.12, \\\n    http/8.0.35, \\\n    webconsole/4.4.12|' etc/org.apache.karaf.features.cfg; \
    grep -qx '    webconsole/4.4.12' etc/org.apache.karaf.features.cfg; \
    grep -qx '    http/8.0.35, \\' etc/org.apache.karaf.features.cfg

COPY users.properties /opt/apache-karaf/etc/users.properties
COPY vs-console-probe.sh /opt/vs/vs-console-probe.sh
RUN chmod 0644 /opt/apache-karaf/etc/users.properties \
 && chmod 0755 /opt/vs/vs-console-probe.sh

EXPOSE 8181 8101
