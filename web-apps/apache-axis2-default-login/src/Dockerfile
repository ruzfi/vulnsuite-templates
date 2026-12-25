FROM tomcat:9.0.115-jdk17-temurin-noble@sha256:fcf35a12fc228567f91484b076f40d3d6528c15beb7e24f13ade176bf4b6b2ca

RUN set -eux; \
    curl -fsSL --retry 3 -o /tmp/axis2.war https://repo1.maven.org/maven2/org/apache/axis2/axis2-webapp/1.8.2/axis2-webapp-1.8.2.war; \
    echo "683b2d73fb59adda7857005af8074689be1af769d2d8e709f9fde996e0e63d0d  /tmp/axis2.war" | sha256sum -c -; \
    mkdir -p /usr/local/tomcat/webapps/axis2; \
    cd /usr/local/tomcat/webapps/axis2; \
    jar xf /tmp/axis2.war; \
    rm -f /tmp/axis2.war

COPY axis2-admin.sed /opt/vs/axis2-admin.sed
RUN sed -i -f /opt/vs/axis2-admin.sed /usr/local/tomcat/webapps/axis2/WEB-INF/conf/axis2.xml

COPY probe-service /opt/vs/probe-service
COPY vs-axis2-probe.sh /opt/vs/vs-axis2-probe.sh
RUN set -eux; \
    chmod 0755 /opt/vs/vs-axis2-probe.sh; \
    cd /opt/vs/probe-service; \
    javac --release 8 VsProbe.java; \
    jar cf /opt/vs/VsProbe.aar VsProbe.class META-INF/services.xml; \
    rm -f VsProbe.class
