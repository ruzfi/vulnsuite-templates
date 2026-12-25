# H2O-3 3.44.0.3 run as a single-node cluster (java -jar h2o.jar) as the
# unprivileged user h2o. h2o.jar is the server jar upstream ships inside its
# Python package; it is taken unmodified from the h2o 3.44.0.3 sdist on PyPI.
# Both the sdist and the jar are checked against SHA256SUMS.
#
# conf/ of this build context is copied to /opt/h2o/conf: flatfile.txt in both
# states (a fixed member list, which turns off multicast discovery so the node
# never joins another H2O on the same network), and realm.properties in the
# patched state only (overlaid). The state command decides whether the server
# is started with -hash_login.
#
# Both stages use the same digest-pinned, multi-arch eclipse-temurin:17-jre
# image (it already carries curl, which the download and the probe use, so no
# packages are installed).

FROM eclipse-temurin:17-jre-jammy@sha256:5a08413e590b6e5a47435cd77447bd965c76317a627dcc9b8239a43db5bde096 AS fetch
WORKDIR /src
COPY SHA256SUMS ./
RUN set -eux; \
    f="h2o-3.44.0.3.tar.gz"; \
    curl -fsSL --retry 5 -o "$f" "https://files.pythonhosted.org/packages/10/fe/fee69dab2ef122ef84ff47090e5c76a7e88d1c14fa66a620bcb7a2885a26/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    tar xzf "$f" --strip-components=4 h2o-3.44.0.3/h2o/backend/bin/h2o.jar; \
    grep ' h2o.jar$' SHA256SUMS | sha256sum -c -

FROM eclipse-temurin:17-jre-jammy@sha256:5a08413e590b6e5a47435cd77447bd965c76317a627dcc9b8239a43db5bde096
RUN groupadd -g 1000 h2o && useradd -u 1000 -g 1000 -m -d /home/h2o -s /bin/bash h2o && mkdir -p /opt/h2o
COPY --from=fetch /src/h2o.jar /opt/h2o/h2o.jar
COPY conf/ /opt/h2o/conf/
COPY --chown=1000:1000 vs-service-token /home/h2o/vs-service-token
COPY vs-h2o-probe /usr/local/bin/vs-h2o-probe
RUN chmod 0755 /usr/local/bin/vs-h2o-probe && chmod 0600 /home/h2o/vs-service-token && chmod 0644 /opt/h2o/h2o.jar /opt/h2o/conf/*
USER 1000:1000
WORKDIR /home/h2o
EXPOSE 54321
CMD ["java", "-Xmx1g", "-jar", "/opt/h2o/h2o.jar", "-port", "54321", "-name", "vs-h2o", "-flatfile", "/opt/h2o/conf/flatfile.txt"]
