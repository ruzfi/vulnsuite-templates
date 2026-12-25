# Gitblit GO installed from the upstream release archive on GitHub and run in
# the foreground the way the archive's gitblit.sh does, with the data folder
# it ships. The only settings changed are three listener ports, given on the
# command line: plain HTTP on 8080, the HTTPS listener off and the SSH
# transport off (its key setup loads a JNA build without an arm64 library).
#
# users.conf in this build context replaces data/users.conf. In the
# vulnerable state it is byte for byte the archive's file (a verify probe
# compares the two); the patched state overlays one with the admin password
# changed.
# The archive's own copy is kept as data/users.conf.dist and the file this
# state was built with as /opt/vs/users.conf.state, for the probes (Gitblit
# rewrites data/users.conf with a password hash after the first login).
#
# Both stages use the same digest-pinned eclipse-temurin:8-jre image (it
# already carries curl, so no packages are installed). The archive is
# checked against SHA256SUMS, the sum the GitHub release publishes.

FROM eclipse-temurin:8-jre@sha256:1ddd5cc9ac1dac409c938e97db3e39553e89355632cd93ef3bd2604c42a2adc2 AS fetch
WORKDIR /src
COPY SHA256SUMS VERSION ./
RUN set -eux; \
    v="$(cat VERSION)"; \
    f="gitblit-$v.tar.gz"; \
    curl -fsSL --retry 5 -o "$f" "https://github.com/gitblit-org/gitblit/releases/download/v$v/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    tar xzf "$f"; \
    mv "gitblit-$v" /opt/gitblit; \
    cp /opt/gitblit/data/users.conf /opt/gitblit/data/users.conf.dist

FROM eclipse-temurin:8-jre@sha256:1ddd5cc9ac1dac409c938e97db3e39553e89355632cd93ef3bd2604c42a2adc2
RUN groupadd -r -g 8117 gitblit && useradd -r -M -g gitblit -u 8117 -d /opt/gitblit gitblit
COPY --from=fetch --chown=gitblit:gitblit /opt/gitblit /opt/gitblit
COPY --chown=gitblit:gitblit users.conf /opt/gitblit/data/users.conf
COPY users.conf /opt/vs/users.conf.state
COPY vs-login.sh /opt/vs/vs-login.sh
RUN chmod 0755 /opt/vs/vs-login.sh
USER gitblit
WORKDIR /opt/gitblit
EXPOSE 8080
CMD ["java", "-cp", "gitblit.jar:ext/*", "com.gitblit.GitBlitServer", "--baseFolder", "data", "--httpPort", "8080", "--httpsPort", "0", "--sshPort", "0"]
