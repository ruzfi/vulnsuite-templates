# net-snmp's snmpd from the Debian 13 package, answering on UDP and TCP 161.
# ./snmpd.conf selects the state: the file in this context opens SNMPv1/v2c to
# every source with the read community "public" and the write community
# "private" (the misconfiguration); the patched state overlays a copy that has
# no community at all and grants access to one SNMPv3 authPriv user instead.
# Nothing else differs between the two images.
#
# The base is pinned by digest and the packages come from snapshot.debian.org
# at a fixed timestamp, so the net-snmp build cannot drift; apt still verifies
# the signed Release files.
FROM debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261105T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261105T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends snmpd=5.9.4+dfsg-2+deb13u1 snmp=5.9.4+dfsg-2+deb13u1 \
 && rm -rf /var/lib/apt/lists/*
COPY usm-user.conf /var/lib/snmp/snmpd.conf
COPY vs-snmp-probe.sh /usr/local/bin/vs-snmp-probe
COPY snmpd.conf /etc/snmp/snmpd.conf
RUN set -eux; \
    chown Debian-snmp:Debian-snmp /var/lib/snmp/snmpd.conf; \
    chmod 0600 /var/lib/snmp/snmpd.conf; \
    chmod 0644 /etc/snmp/snmpd.conf; \
    chmod 0755 /usr/local/bin/vs-snmp-probe
EXPOSE 161/udp 161/tcp
CMD ["/usr/sbin/snmpd", "-LOw", "-u", "Debian-snmp", "-g", "Debian-snmp", "-I", "-smux,mteTrigger,mteTriggerConf", "-f"]
