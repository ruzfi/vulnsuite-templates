#!/bin/sh
# Usage: vs-seed.sh [change-password]
# Waits until the frontend accepts the shipped Admin account. With
# "change-password" it then changes that account's password through
# user.update, as the administrator would on first use.
API=http://127.0.0.1:8080/api_jsonrpc.php
OLD=zabbix
NEW=Vs-7kR2pW9xQm4Zt6Hc8Jd3
call() {
  curl -s -H 'Content-Type: application/json-rpc' ${2:+-H "Authorization: Bearer $2"} -d "$1" "$API"
}
i=0
while :; do
  admin=$(call '{"jsonrpc":"2.0","method":"user.login","params":{"username":"Admin","password":"'"$OLD"'"},"id":1}' | sed -n 's/.*"result":"\([0-9a-f]*\)".*/\1/p')
  [ -n "$admin" ] && break
  i=$((i + 1)); [ "$i" -lt 30 ] || { echo "frontend not ready" >&2; exit 1; }
  sleep 2
done
if [ "$1" = "change-password" ]; then
  call '{"jsonrpc":"2.0","method":"user.update","params":{"userid":"1","passwd":"'"$NEW"'","current_passwd":"'"$OLD"'"},"id":2}' "$admin" | grep -q '"userids":\["1"\]' || { echo "could not change the Admin password" >&2; exit 1; }
else
  call '{"jsonrpc":"2.0","method":"user.logout","params":[],"id":2}' "$admin" >/dev/null
fi
echo seeded
