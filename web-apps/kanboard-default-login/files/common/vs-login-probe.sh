#!/bin/sh
# Verify probe, run inside the target container. It talks to Kanboard over the
# container's own network address, never over loopback.
# Usage: vs-login-probe.sh <password>
# Signs in as admin through the login form with the given password. When the
# form lets it in it reads the application settings and the user list with
# that session, then creates, reads back and removes one empty project over
# the API with the same pair.
ip=$(hostname -i | awk '{print $1}')
case "$ip" in
  ""|127.*) echo "target: non-loopback no"; exit 1 ;;
esac
echo "target: non-loopback yes"
url="http://$ip:80"
pass=$1
jar=$(mktemp)
out=$(mktemp)
hdr=$(mktemp)
trap 'rm -f "$jar" "$out" "$hdr"' EXIT

text() {
  sed 's/<[^>]*>/ /g' "$out" | tr -s ' \t\r\n' ' '
}
rpc() {
  curl -s -u "admin:$pass" -H 'Content-Type: application/json' \
    -d "{\"jsonrpc\":\"2.0\",\"method\":\"$1\",\"id\":1,\"params\":$2}" "$url/jsonrpc.php"
}

curl -s -c "$jar" -o "$out" "$url/login"
token=$(sed -n 's/.*name="csrf_token" value="\([0-9a-f]*\)".*/\1/p' "$out" | head -n 1)
code=$(curl -s -b "$jar" -c "$jar" -o "$out" -D "$hdr" -w '%{http_code}' \
  --data "username=admin&password=$pass&csrf_token=$token" "$url/?controller=AuthController&action=check")
loc=$(tr -d '\r' < "$hdr" | sed -n 's/^[Ll]ocation: //p')
if [ "$code" != 302 ]; then
  msg=$(text | grep -o 'Bad username or password')
  code2=$(curl -s -b "$jar" -o /dev/null -w '%{http_code}' "$url/settings")
  echo "form login: $code [$msg] settings=$code2"
  exit 0
fi
echo "form login: $code $loc"
code=$(curl -s -b "$jar" -o "$out" -w '%{http_code}' "$url/settings")
echo "settings: $code [$(text | grep -o 'Application version: v[0-9.]*')] [$(text | grep -o 'Database driver: [a-z]*')]"
code=$(curl -s -b "$jar" -o "$out" -w '%{http_code}' "$url/users")
echo "users: $code [$(text | grep -o 'admin Administrator' | head -n 1)]"
id=$(rpc createProject '{"name":"vs-probe"}' | sed -n 's/.*"result":\([0-9][0-9]*\).*/\1/p')
[ -n "$id" ] || { echo "project: not created"; exit 1; }
name=$(rpc getProjectById "{\"project_id\":$id}" | grep -o '"name":"vs-probe"')
removed=$(rpc removeProject "{\"project_id\":$id}" | grep -o '"result":true')
left=$(rpc getProjectByName '{"name":"vs-probe"}' | grep -o '"result":[a-z]*')
echo "project: created [$name] removed [$removed] after [$left]"
