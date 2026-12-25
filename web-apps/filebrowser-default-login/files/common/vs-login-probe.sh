#!/bin/sh
# Verify probe, run inside the target container. It talks to File Browser over
# the container's own network address, never over loopback.
# Usage: vs-login-probe.sh [configured-password]
# Logs in as admin with a wrong password, with the default one and, when given,
# with the configured one, then uses each token it gets to read the marker file.
# With the default password it also creates, reads back and deletes one file.
ip=$(hostname -i | awk '{print $1}')
case "$ip" in
  ""|127.*) echo "target: non-loopback no"; exit 1 ;;
esac
echo "target: non-loopback yes"
url="http://$ip:80"
out=$(mktemp)
trap 'rm -f "$out"' EXIT

login() {
  code=$(curl -s -o "$out" -w '%{http_code}' -X POST -H 'Content-Type: application/json' \
    -d "{\"username\":\"admin\",\"password\":\"$1\",\"recaptcha\":\"\"}" "$url/api/login")
  token=
  if [ "$code" = 200 ]; then
    token=$(cat "$out")
  fi
}

get() {
  code=$(curl -s -o "$out" -w '%{http_code}' -H "X-Auth: $1" "$url$2")
}

read_marker() {
  get "$1" /api/users/1
  who="users/1=$code [$(jq -r '"\(.username) admin=\(.perm.admin) execute=\(.perm.execute)"' "$out" 2>/dev/null)]"
  get "$1" /api/resources/
  list="resources=$code [$(jq -r '[.items[].name] | join(",")' "$out" 2>/dev/null)]"
  get "$1" /api/raw/vs-marker.txt
  raw="raw=$code [$(head -c 64 "$out" | tr -d '\n')]"
  echo "$who $list $raw"
}

code=$(curl -s -o "$out" -w '%{http_code}' "$url/api/raw/vs-marker.txt")
echo "no token: raw=$code"

login vs-wrong
echo "admin wrong password: login=$code"

login admin
if [ -n "$token" ]; then
  echo "admin default password: login=$code $(read_marker "$token")"
  c1=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "X-Auth: $token" --data-binary 'vs-probe-write' "$url/api/resources/vs-probe.txt?override=true")
  get "$token" /api/raw/vs-probe.txt
  c2="$code [$(head -c 64 "$out")]"
  c3=$(curl -s -o /dev/null -w '%{http_code}' -X DELETE -H "X-Auth: $token" "$url/api/resources/vs-probe.txt")
  get "$token" /api/raw/vs-probe.txt
  echo "admin default password: create=$c1 readback=$c2 delete=$c3 after=$code"
else
  refused="login=$code [$(head -c 64 "$out" | tr -d '\n')]"
  get admin /api/raw/vs-marker.txt
  echo "admin default password: $refused raw=$code"
fi

if [ -n "$1" ]; then
  login "$1"
  if [ -n "$token" ]; then
    echo "admin configured password: login=$code $(read_marker "$token")"
  else
    echo "admin configured password: login=$code"
  fi
fi
