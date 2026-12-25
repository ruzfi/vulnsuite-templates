# Genuine Apache Flink from the official multi-arch image, running a
# standalone session cluster JobManager (REST API and web UI on 8081).
#
# The first stage compiles the jar the verify probe uploads (job/, one class
# with no dependencies) with a pinned JDK. The second stage is the official
# image with that jar, the probe script and web-options.yaml added;
# web-options.yaml is appended to the image's own conf/config.yaml.
#
# Both states build from this file. They differ in web-options.yaml alone: the
# copy in this context for vulnerable (it sets nothing), and
# files/patched/web-options.yaml for patched.

FROM eclipse-temurin:17-jdk-jammy@sha256:163b4478e9f04b27dfa6e0c598fe27727b7bf79b75acd2638cff9d264c258735 AS job
WORKDIR /build
COPY job/VsFlinkJob.java .
RUN set -eux; \
    mkdir classes; \
    javac --release 11 -d classes VsFlinkJob.java; \
    jar --create --file vs-flink-job.jar --main-class VsFlinkJob -C classes .

FROM flink:2.3.1-java17@sha256:d2241f443a23b2283a8e95286cc604f48a6d6e3d721157c65f758e49d321bf11
USER root
COPY --from=job /build/vs-flink-job.jar /opt/vs/vs-flink-job.jar
COPY vs-flink-probe /usr/local/bin/vs-flink-probe
COPY web-options.yaml /tmp/web-options.yaml
RUN set -eux; \
    chmod 0644 /opt/vs/vs-flink-job.jar; \
    chmod 0755 /usr/local/bin/vs-flink-probe; \
    printf '\n' >> /opt/flink/conf/config.yaml; \
    cat /tmp/web-options.yaml >> /opt/flink/conf/config.yaml; \
    rm -f /tmp/web-options.yaml
USER flink
EXPOSE 8081
CMD ["jobmanager"]
