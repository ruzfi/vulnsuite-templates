FROM apolloconfig/apollo-portal:2.4.0@sha256:90e91feba723154b457a8c0a108e8139a63a0f50a7c2b2b1fb196393efc3286b AS fetch
WORKDIR /src
COPY apollo-release ./
RUN set -eux; \
    . ./apollo-release; \
    curl -fsSL --retry 3 -o /apolloportaldb.sql "https://raw.githubusercontent.com/apolloconfig/apollo/${APOLLO_COMMIT}/scripts/sql/profiles/mysql-default/apolloportaldb.sql"; \
    echo "${APOLLO_PORTAL_SQL_SHA256}  /apolloportaldb.sql" | sha256sum -c -

FROM mysql:8.0@sha256:7dcddc01f13bab2f15cde676d44d01f61fc9f99fe7785e86196dfc07d358ae2b
COPY --from=fetch /apolloportaldb.sql /docker-entrypoint-initdb.d/10-apolloportaldb.sql
RUN chmod 0644 /docker-entrypoint-initdb.d/10-apolloportaldb.sql
