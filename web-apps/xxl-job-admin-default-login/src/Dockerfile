FROM maven:3.9.9-eclipse-temurin-8@sha256:e20e4fc05fb5480c884a1f750c362ed0e91aca15cec5736e12796713710ec9b3 AS build
WORKDIR /src
COPY xxl-job-release ./
RUN set -eux; \
    . ./xxl-job-release; \
    curl -fsSL --retry 3 -o /tmp/xxl-job.tar.gz "https://github.com/xuxueli/xxl-job/archive/refs/tags/v${XXL_JOB_VERSION}.tar.gz"; \
    echo "${XXL_JOB_SHA256}  /tmp/xxl-job.tar.gz" | sha256sum -c -; \
    test "$(gzip -dc /tmp/xxl-job.tar.gz | git get-tar-commit-id)" = "${XXL_JOB_COMMIT}"; \
    tar -xzf /tmp/xxl-job.tar.gz --strip-components=1; \
    mvn -B -q --strict-checksums -pl xxl-job-admin -am -DskipTests package; \
    cp "xxl-job-admin/target/xxl-job-admin-${XXL_JOB_VERSION}.jar" /app.jar

FROM eclipse-temurin:8u442-b06-jre@sha256:3f636f81705a7fb3755c1031c59193c69552043c59c6a707a727086b01ec7c24
ENV PARAMS="" JAVA_OPTS="-Xmx384m" DB_HOST="db"
COPY --from=build /app.jar /app.jar
RUN useradd --system --create-home xxl \
 && mkdir -p /data/applogs/xxl-job \
 && chown -R xxl /data/applogs
USER xxl
EXPOSE 8080
ENTRYPOINT ["bash", "-c", "until (exec 3<>/dev/tcp/$DB_HOST/3306) 2>/dev/null; do sleep 2; done; exec java $JAVA_OPTS -jar /app.jar $PARAMS"]
