# Apache ActiveMQ Classic 6.4.0 installed from the Apache release tarball and
# run in the foreground (bin/activemq console), the way the official
# apache/activemq-classic image does it.
#
# The tarball comes from archive.apache.org and is checked against SHA256SUMS
# (computed from the file Apache serves, after checking it against Apache's
# published .sha512 file). No packages are installed: the base image already
# carries curl.
#
# Two shipped settings are changed in both states, because the release keeps
# the web console on loopback: the http connector binds 0.0.0.0 instead of
# 127.0.0.1 (conf/jetty-spring.properties) and the console's client allow-list
# takes every address instead of loopback only (conf/jetty/jetty-security.xml).
# Each edit is checked, so the build fails if upstream's files change shape.
#
# users.properties is the realm file the console and Jolokia authenticate
# against. The copy in this directory is byte-identical to the one in the
# tarball, which is kept as /opt/users.properties.dist so a verify probe can
# compare the two; the patched state overlays its own copy.

FROM eclipse-temurin:17.0.17_10-jre-noble@sha256:3421d7f073ded5491600707946dd7593502bdc87a18b3f234e7069574fb80401

ENV ACTIVEMQ_HOME=/opt/apache-activemq
WORKDIR /tmp/activemq-dist
COPY SHA256SUMS ./
RUN set -eux; \
    f="apache-activemq-6.4.0-bin.tar.gz"; \
    curl -fsSL --retry 5 -o "$f" "https://archive.apache.org/dist/activemq/6.4.0/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    tar xzf "$f" -C /opt; \
    mv /opt/apache-activemq-6.4.0 "$ACTIVEMQ_HOME"; \
    cd /; rm -rf /tmp/activemq-dist

WORKDIR /opt/apache-activemq
RUN set -eux; \
    cp conf/users.properties /opt/users.properties.dist; \
    sed -i 's|^jetty\.http\.host=127\.0\.0\.1$|jetty.http.host=0.0.0.0|' conf/jetty-spring.properties; \
    grep -qx 'jetty.http.host=0.0.0.0' conf/jetty-spring.properties; \
    sed -i -e 's|<Item>127\.0\.0\.1</Item>|<Item>0.0.0.0/0</Item>|' -e 's|<Item>::1</Item>|<Item>::/0</Item>|' conf/jetty/jetty-security.xml; \
    grep -q '<Item>0.0.0.0/0</Item>' conf/jetty/jetty-security.xml; \
    grep -q '<Item>::/0</Item>' conf/jetty/jetty-security.xml

COPY users.properties /opt/apache-activemq/conf/users.properties
COPY vs-console-probe.sh /opt/vs/vs-console-probe.sh
RUN chmod 0644 /opt/apache-activemq/conf/users.properties \
 && chmod 0755 /opt/vs/vs-console-probe.sh

# ACTIVEMQ_OPTS is the script's default (logging, the JAAS login.config the
# web console authenticates against) with a smaller heap.
ENV ACTIVEMQ_OPTS="-Xms64M -Xmx384M -Djava.util.logging.config.file=logging.properties -Djava.security.auth.login.config=/opt/apache-activemq/conf/login.config"
EXPOSE 8161
CMD ["/opt/apache-activemq/bin/activemq", "console"]
