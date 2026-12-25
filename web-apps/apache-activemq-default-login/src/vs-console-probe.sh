#!/bin/sh
# Talks to the web console over the container's own network address, which
# Jetty sees as a remote client, never over loopback.
IP=$(hostname -i | awk '{print $1}')
B="http://$IP:8161"
O="Origin: http://localhost:8161"
Q=vs.probe
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

case "$IP" in 127.*|"") echo "target: non-loopback no" ;; *) echo "target: non-loopback yes" ;; esac

code() { curl -s -m 20 -o /dev/null -w '%{http_code}' "$@"; }
jolokia() {
  curl -s -m 20 -o "$W/j" -w '%{http_code}' -u "$1" -H 'Content-Type: application/json' -H "$O" \
    -d "{\"type\":\"read\",\"mbean\":\"org.apache.activemq:type=Broker,brokerName=localhost\",\"attribute\":\"$2\"}" "$B/api/jolokia/"
}
queue() { jolokia "$1" Queues >/dev/null; if grep -q "destinationName=$Q," "$W/j"; then echo present; else echo absent; fi; }
secret() {
  curl -s -m 20 -u "$1" -c "$W/c" -b "$W/c" "$B/admin/queues.jsp" \
    | sed -n 's/.*name="secret" value="\([0-9a-f-]*\)".*/\1/p' | head -n 1
}

echo "no credentials: console=$(code "$B/admin/") jolokia=$(code -H 'Content-Type: application/json' -H "$O" -d '{"type":"version"}' "$B/api/jolokia/")"
echo "admin wrong password: console=$(code -u admin:vs-wrong "$B/admin/")"

c=$(curl -s -m 20 -o "$W/a" -w '%{http_code}' -u admin:admin "$B/admin/queues.jsp")
t=$(sed -n 's/.*<title>\(.*\)<\/title>.*/\1/p' "$W/a" | head -n 1)
j=$(jolokia admin:admin BrokerVersion)
v=$(sed -n 's/.*"value":"\([^"]*\)".*/\1/p' "$W/j")
echo "admin default password: console=$c [${t:-none}] jolokia=$j [BrokerVersion ${v:-none}]"

s=$(secret admin:admin)
c=$(code -u admin:admin -c "$W/c" -b "$W/c" -d "JMSDestination=$Q&JMSDestinationType=queue&secret=$s" "$B/admin/createDestination.action")
echo "admin default password: create queue=$c queue=$(queue admin:admin)"
s=$(secret admin:admin)
c=$(code -u admin:admin -c "$W/c" -b "$W/c" "$B/admin/deleteDestination.action?JMSDestination=$Q&JMSDestinationType=queue&secret=$s")
echo "admin default password: delete queue=$c queue=$(queue admin:admin)"

p=$(sed -n 's/^admin=//p' /opt/apache-activemq/conf/users.properties)
if [ "$p" = admin ]; then k=default; else k=changed; fi
j=$(jolokia "admin:$p" BrokerVersion)
v=$(sed -n 's/.*"value":"\([^"]*\)".*/\1/p' "$W/j")
echo "admin configured password ($k): jolokia=$j [BrokerVersion ${v:-none}] queue=$(queue "admin:$p")"
