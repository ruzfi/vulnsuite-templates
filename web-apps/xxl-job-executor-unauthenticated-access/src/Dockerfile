FROM maven:3.9.9-eclipse-temurin-8@sha256:e20e4fc05fb5480c884a1f750c362ed0e91aca15cec5736e12796713710ec9b3 AS build
WORKDIR /src
COPY xxl-job-release ./
RUN set -eux; \
    . ./xxl-job-release; \
    curl -fsSL --retry 3 -o /tmp/xxl-job.tar.gz "https://github.com/xuxueli/xxl-job/archive/refs/tags/v${XXL_JOB_VERSION}.tar.gz"; \
    echo "${XXL_JOB_SHA256}  /tmp/xxl-job.tar.gz" | sha256sum -c -; \
    test "$(gzip -dc /tmp/xxl-job.tar.gz | git get-tar-commit-id)" = "${XXL_JOB_COMMIT}"; \
    tar -xzf /tmp/xxl-job.tar.gz --strip-components=1; \
    mvn -B -q --strict-checksums -pl xxl-job-executor-samples/xxl-job-executor-sample-springboot -am -DskipTests package; \
    cp "xxl-job-executor-samples/xxl-job-executor-sample-springboot/target/xxl-job-executor-sample-springboot-${XXL_JOB_VERSION}.jar" /app.jar

FROM eclipse-temurin:8u442-b06-jre@sha256:3f636f81705a7fb3755c1031c59193c69552043c59c6a707a727086b01ec7c24
ENV PARAMS="" JAVA_OPTS="-Xmx256m"
RUN set -eux; \
    rm -f /etc/apt/sources.list.d/ubuntu.sources; \
    printf '%s\n' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20250301T000000Z noble main' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20250301T000000Z noble-updates main' \
      'deb [check-valid-until=no] https://snapshot.ubuntu.com/ubuntu/20250301T000000Z noble-security main' \
      > /etc/apt/sources.list; \
    apt-get -o Acquire::Retries=5 update; \
    DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Retries=5 install -y --no-install-recommends iputils-ping; \
    rm -rf /var/lib/apt/lists/*
COPY --from=build /app.jar /app.jar
COPY vs-xxl-probe /usr/local/bin/vs-xxl-probe
RUN chmod 0755 /usr/local/bin/vs-xxl-probe \
 && useradd --system --create-home xxl \
 && mkdir -p /data/applogs/xxl-job \
 && chown -R xxl /data/applogs
USER xxl
EXPOSE 9999
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app.jar $PARAMS"]
