# Stock Apache Tomcat on the official multi-arch image, serving its own default
# ROOT webapp. Safe by default (CMD is "catalina.sh run"); the vulnerable state
# starts it with "catalina.sh jpda run" and JPDA_ADDRESS=*:8000, which exposes
# the JDWP debug agent on every interface. The image is identical in both
# states (see the per-state command in contract.yaml).
FROM tomcat:9.0.125-jdk17-temurin-noble@sha256:6b0ed4d5deb7409f906eb005cea9de84464d427054299ecd6282e0429dcbf5fc
RUN cp -a /usr/local/tomcat/webapps.dist/ROOT /usr/local/tomcat/webapps/ROOT
COPY JdwpProbe.java /opt/vs/JdwpProbe.java
EXPOSE 8080 8000
CMD ["catalina.sh", "run"]
