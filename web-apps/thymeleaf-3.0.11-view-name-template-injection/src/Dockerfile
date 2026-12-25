FROM maven:3.9.9-eclipse-temurin-8@sha256:e20e4fc05fb5480c884a1f750c362ed0e91aca15cec5736e12796713710ec9b3 AS build
WORKDIR /src
COPY pom.xml THYMELEAF_VERSION ./
COPY src ./src
RUN set -eux; \
    v="$(tr -d '[:space:]' < THYMELEAF_VERSION)"; \
    case "$v" in 3.0.11.RELEASE|3.0.12.RELEASE) ;; *) echo "unexpected THYMELEAF_VERSION: $v" >&2; exit 1 ;; esac; \
    mvn -B -q --strict-checksums -Dthymeleaf.version="$v" package -DskipTests; \
    jar tf target/welcome.jar | grep '^BOOT-INF/lib/thymeleaf-\(spring5-\)\?3\.' | sort > libs.txt; \
    cat libs.txt; \
    test "$(wc -l < libs.txt)" -eq 2; \
    grep -qx "BOOT-INF/lib/thymeleaf-$v.jar" libs.txt; \
    grep -qx "BOOT-INF/lib/thymeleaf-spring5-$v.jar" libs.txt; \
    jar tf target/welcome.jar | grep -qx 'BOOT-INF/lib/spring-boot-2.2.12.RELEASE.jar'

FROM eclipse-temurin:8u442-b06-jre@sha256:3f636f81705a7fb3755c1031c59193c69552043c59c6a707a727086b01ec7c24
COPY --from=build /src/target/welcome.jar /app/welcome.jar
RUN useradd -r -u 1001 -d /app -s /usr/sbin/nologin welcome
USER welcome
EXPOSE 8080
CMD ["java", "-jar", "/app/welcome.jar"]
