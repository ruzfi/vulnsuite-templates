FROM maven:3.9.9-eclipse-temurin-17@sha256:f58d59b6273e785ac0a4477f6e9b5ba1d7731c75b906c0f7b34076f1851318cc AS build
WORKDIR /src
COPY pom.xml DRUID_SHA256 ./
COPY src ./src
RUN set -eux; \
    mvn -B -q --strict-checksums package -DskipTests; \
    mkdir unpacked; \
    (cd unpacked && jar xf ../target/druidmonitordemo.jar BOOT-INF/lib); \
    test "$(ls unpacked/BOOT-INF/lib | grep -c -E '^(druid|h2)-')" -eq 3; \
    cp DRUID_SHA256 unpacked/BOOT-INF/lib/SUM; \
    (cd unpacked/BOOT-INF/lib && sha256sum -c SUM)

FROM eclipse-temurin:17.0.13_11-jre@sha256:38e0afc86a10bf4cadbf1586fb617b3a9a4d09c9a0be882e29ada4ed0895fc84
COPY --from=build /src/target/druidmonitordemo.jar /app/druidmonitordemo.jar
RUN useradd --system --create-home druidapp
USER druidapp
EXPOSE 8080
CMD ["java", "-jar", "/app/druidmonitordemo.jar"]
