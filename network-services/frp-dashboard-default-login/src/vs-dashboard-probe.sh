#!/bin/sh
# Talks to the dashboard over the container's own network address, never over
# loopback. Read-only: it lists the registered tcp proxies and reads the
# server summary.
IP=$(hostname -i | awk '{print $1}')
B="http://$IP:7500"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

case "$IP" in 127.*|"") echo "target: non-loopback no" ;; *) echo "target: non-loopback yes" ;; esac

# code <path> [user:password]
code() {
  : > "$W/b"
  if [ -n "$2" ]; then
    wget -S -q -T 20 -O "$W/b" --header "Authorization: Basic $(printf '%s' "$2" | base64)" "$B$1" 2> "$W/h"
  else
    wget -S -q -T 20 -O "$W/b" "$B$1" 2> "$W/h"
  fi
  c=$(sed -n 's/^ *HTTP\/1\.[01] \([0-9][0-9][0-9]\).*/\1/p' "$W/h" | tail -n 1)
  echo "${c:-000}"
}
proxy() {
  n=$(sed -n 's/^{"proxies":\[{"name":"\([^"]*\)".*/\1/p' "$W/b")
  r=$(sed -n 's/.*"remote_port":\([0-9]*\).*/\1/p' "$W/b")
  s=$(sed -n 's/.*"status":"\([^"]*\)".*/\1/p' "$W/b")
  if [ -n "$n" ]; then echo "$n remote_port=$r $s"; else echo none; fi
}
info() {
  v=$(sed -n 's/^{"version":"\([^"]*\)".*/\1/p' "$W/b")
  n=$(sed -n 's/.*"client_counts":\([0-9]*\).*/\1/p' "$W/b")
  if [ -n "$v" ]; then echo "version=$v client_counts=$n"; else echo none; fi
}

echo "no credentials: proxy/tcp=$(code /api/proxy/tcp)"
echo "admin wrong password: proxy/tcp=$(code /api/proxy/tcp admin:vs-wrong)"
c=$(code /api/proxy/tcp admin:admin); p=$(proxy)
i=$(code /api/serverinfo admin:admin)
echo "admin default password: proxy/tcp=$c [$p] serverinfo=$i [$(info)]"

u=$(sed -n 's/^dashboard_user *= *//p' /etc/frp/frps.ini)
p=$(sed -n 's/^dashboard_pwd *= *//p' /etc/frp/frps.ini)
if [ -z "$p" ]; then k="not set"; else k=set; fi
c=$(code /api/proxy/tcp "${u:-admin}:${p:-admin}")
echo "admin configured password ($k): proxy/tcp=$c [$(proxy)]"
