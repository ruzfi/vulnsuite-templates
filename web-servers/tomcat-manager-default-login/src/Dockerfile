FROM tomcat:10.1.63-jdk21-temurin-noble@sha256:4597a211f063fd6a0610557e2a23e138d3d10896e8082c048330c6588d2ab85d

RUN cp -a /usr/local/tomcat/webapps.dist/ROOT /usr/local/tomcat/webapps.dist/manager /usr/local/tomcat/webapps/

COPY tomcat-users.xml /usr/local/tomcat/conf/tomcat-users.xml
COPY manager-context.xml /usr/local/tomcat/webapps/manager/META-INF/context.xml

COPY marker/index.txt /opt/vs/marker/index.txt
COPY vs-manager-probe.sh /opt/vs/vs-manager-probe.sh
RUN chmod 0644 /usr/local/tomcat/conf/tomcat-users.xml /usr/local/tomcat/webapps/manager/META-INF/context.xml \
 && chmod 0755 /opt/vs/vs-manager-probe.sh \
 && cd /opt/vs/marker && jar cf /opt/vs/vsprobe.war index.txt
