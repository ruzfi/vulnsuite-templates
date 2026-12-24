# Genuine Apache Hadoop, from the official binary release (the Apache download
# CDN while the release is current, archive.apache.org afterwards),
# running a single-node YARN cluster: one ResourceManager (REST API and web UI
# on 8088) and one NodeManager in the same container.
#
# hadoop-release names the release and its checksums. The tarball is checked
# against the sha512 Apache publishes next to it and the sha256 recorded here.
# Only the YARN daemons are needed, so the documentation, the tools module,
# the shaded client jars and the x86-64 native libraries are removed (YARN
# runs on the pure Java code paths on every architecture). The HDFS and
# MapReduce modules stay because the launcher scripts refuse to start without
# them.
#
# Both states share yarn-site.xml and the same pinned JRE base, which already
# ships bash and curl, so no package is installed. They differ in core-site.xml
# alone: the copy in this context for vulnerable, files/patched/core-site.xml
# for patched.

FROM eclipse-temurin:11-jre-jammy@sha256:22a7a164657075683c69d83e55183586b1f0e72106cb11bbb96c77e32d4c92f4
COPY hadoop-release /tmp/hadoop-release
RUN set -eux; \
    . /tmp/hadoop-release; \
    f="hadoop-${HADOOP_VERSION}.tar.gz"; \
    p="hadoop/common/hadoop-${HADOOP_VERSION}/$f"; \
    curl -fsSL --retry 3 -o "/tmp/$f" "https://dlcdn.apache.org/$p" \
     || curl -fsSL --retry 3 -o "/tmp/$f" "https://archive.apache.org/dist/$p"; \
    echo "${HADOOP_SHA512}  /tmp/$f" | sha512sum -c -; \
    echo "${HADOOP_SHA256}  /tmp/$f" | sha256sum -c -; \
    mkdir -p /opt/hadoop; \
    tar -xzf "/tmp/$f" -C /opt/hadoop --strip-components=1 \
        --exclude="hadoop-${HADOOP_VERSION}/share/doc" \
        --exclude="hadoop-${HADOOP_VERSION}/share/hadoop/tools" \
        --exclude="hadoop-${HADOOP_VERSION}/share/hadoop/client" \
        --exclude="hadoop-${HADOOP_VERSION}/lib/native" \
        --exclude="*/sources" --exclude="*/jdiff" --exclude="*/test"; \
    rm -f "/tmp/$f" /tmp/hadoop-release; \
    groupadd -g 1000 hadoop; \
    useradd -u 1000 -g 1000 -m -d /home/hadoop -s /bin/bash hadoop; \
    mkdir -p /opt/hadoop/logs; \
    chown hadoop:hadoop /opt/hadoop/logs
COPY core-site.xml yarn-site.xml /opt/hadoop/etc/hadoop/
COPY vs-yarn-start vs-yarn-probe /usr/local/bin/
RUN chmod 0644 /opt/hadoop/etc/hadoop/core-site.xml /opt/hadoop/etc/hadoop/yarn-site.xml \
 && chmod 0755 /usr/local/bin/vs-yarn-start /usr/local/bin/vs-yarn-probe
ENV HADOOP_HOME=/opt/hadoop \
    HADOOP_HEAPSIZE_MAX=256m \
    PATH=/opt/hadoop/bin:/opt/java/openjdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
USER hadoop
WORKDIR /home/hadoop
EXPOSE 8088
CMD ["/usr/local/bin/vs-yarn-start"]
