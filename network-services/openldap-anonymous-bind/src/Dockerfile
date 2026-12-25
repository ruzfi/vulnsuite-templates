# OpenLDAP slapd from the Debian 13 package, listening on port 389.
# ./config.ldif selects the state. The file in this context is the package's
# own /usr/share/slapd/slapd.init.ldif with the suffix and the root password
# filled in, so anonymous binds are accepted and the database ACL ends in
# "to * by * read" (the misconfiguration); the patched state overlays a copy
# that adds "olcDisallows: bind_anon" and "olcRequires: authc". Nothing else
# differs between the two images.
#
# The base is pinned by digest and the packages come from snapshot.debian.org
# at a fixed timestamp, so the slapd build cannot drift; apt still verifies
# the signed Release files. ldap-utils is installed only as the LDAP client
# the exec verify probes drive.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends slapd=2.6.10+dfsg-1 ldap-utils=2.6.10+dfsg-1 \
 && rm -rf /var/lib/apt/lists/*
COPY vs-init.sh /usr/local/bin/vs-init
COPY vs-ldap-probe.sh /usr/local/bin/vs-ldap-probe
COPY vs-ldap-nobind.sh /usr/local/bin/vs-ldap-nobind
COPY config.ldif seed.ldif /usr/local/share/vs-ldap/
RUN set -eux; \
    chmod 0755 /usr/local/bin/vs-init /usr/local/bin/vs-ldap-probe /usr/local/bin/vs-ldap-nobind; \
    rm -rf /etc/ldap/slapd.d /var/lib/ldap; \
    mkdir -p /etc/ldap/slapd.d /var/lib/ldap /var/run/slapd; \
    slapadd -n 0 -F /etc/ldap/slapd.d -l /usr/local/share/vs-ldap/config.ldif; \
    slapadd -n 1 -F /etc/ldap/slapd.d -l /usr/local/share/vs-ldap/seed.ldif; \
    chown -R openldap:openldap /etc/ldap/slapd.d /var/lib/ldap /var/run/slapd
EXPOSE 389
CMD ["/usr/local/bin/vs-init"]
