#!/bin/sh
# Talks to the web console and the SSH console over the container's own
# network address, never over loopback.
IP=$(hostname -i | awk '{print $1}')
B="http://$IP:8181/system/console"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

case "$IP" in 127.*|"") echo "target: non-loopback no" ;; *) echo "target: non-loopback yes" ;; esac

code() { curl -s -m 20 -o "$W/b" -w '%{http_code}' "$@"; }
title() { t=$(sed -n 's/.*<title>\(.*\)<\/title>.*/\1/p' "$W/b" | head -n 1); echo "${t:-none}"; }
count() { n=$(sed -n 's/^{"status":"Bundle information: \([0-9]*\) bundles in total.*/\1/p' "$W/b" | head -n 1); if [ -n "$n" ] && [ "$n" -gt 50 ]; then echo listed; else echo none; fi; }
ssh_version() {
  v=$(echo system:version | timeout 60 /opt/apache-karaf/bin/client -h "$IP" -a 8101 -u karaf -p "$1" -r 0 -b 2>/dev/null | tr -d '\r' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | head -n 1)
  echo "${v:-refused}"
}

echo "no credentials: console=$(code "$B/bundles")"
echo "karaf wrong password: console=$(code -u karaf:vs-wrong "$B/bundles") ssh=$(ssh_version vs-wrong)"
c=$(code -u karaf:karaf "$B/bundles"); t=$(title)
j=$(code -u karaf:karaf "$B/bundles.json")
echo "karaf default password: console=$c [$t] bundles.json=$j [$(count)] ssh=$(ssh_version karaf)"

p=$(sed -n 's/^karaf = \([^,]*\),.*/\1/p' /opt/apache-karaf/etc/users.properties)
if [ "$p" = karaf ]; then k=default; else k=changed; fi
c=$(code -u "karaf:$p" "$B/bundles"); t=$(title)
echo "karaf configured password ($k): console=$c [$t] ssh=$(ssh_version "$p")"
