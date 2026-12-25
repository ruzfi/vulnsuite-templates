FROM maven:3.9-eclipse-temurin-17@sha256:1a352420f7aba21f5ad08df31bab55f74c013fb491f1ae8ab1dd7ff9ed698584 AS build
WORKDIR /src
COPY pom.xml .
COPY src ./src
RUN mvn -B -q --strict-checksums package -DskipTests

FROM eclipse-temurin:17-jre@sha256:e04fa72be13b257a59fdec6dc14af78c8f80f035d3c1ed4e03e45552a231d4c8
COPY --from=build /src/target/heapdumpdemo.jar /app/heapdumpdemo.jar
COPY vs-heapdump-probe.sh /usr/local/bin/vs-heapdump-probe.sh
RUN chmod 0755 /usr/local/bin/vs-heapdump-probe.sh
EXPOSE 8080
CMD ["java", "-Xmx64m", "-jar", "/app/heapdumpdemo.jar"]
