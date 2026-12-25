FROM maven:3.9.9-eclipse-temurin-8@sha256:e20e4fc05fb5480c884a1f750c362ed0e91aca15cec5736e12796713710ec9b3 AS fetch
WORKDIR /src
COPY xxl-job-release ./
RUN set -eux; \
    . ./xxl-job-release; \
    curl -fsSL --retry 3 -o /tmp/xxl-job.tar.gz "https://github.com/xuxueli/xxl-job/archive/refs/tags/v${XXL_JOB_VERSION}.tar.gz"; \
    echo "${XXL_JOB_SHA256}  /tmp/xxl-job.tar.gz" | sha256sum -c -; \
    test "$(gzip -dc /tmp/xxl-job.tar.gz | git get-tar-commit-id)" = "${XXL_JOB_COMMIT}"; \
    tar -xzf /tmp/xxl-job.tar.gz --strip-components=1 "xxl-job-${XXL_JOB_VERSION}/doc/db/tables_xxl_job.sql"; \
    cp doc/db/tables_xxl_job.sql /tables_xxl_job.sql

FROM mysql:8.0@sha256:7dcddc01f13bab2f15cde676d44d01f61fc9f99fe7785e86196dfc07d358ae2b
COPY --from=fetch /tables_xxl_job.sql /docker-entrypoint-initdb.d/10-tables_xxl_job.sql
RUN chmod 0644 /docker-entrypoint-initdb.d/10-tables_xxl_job.sql
