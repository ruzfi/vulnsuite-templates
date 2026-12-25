#!/bin/sh
# Usage: vs-seed.sh [change-password]
# Waits until Kanboard has created its database and accepts the shipped admin
# account. With "change-password" it then changes that account's password
# through the web form at /user/1/password, as the administrator would on
# first use.
URL=http://127.0.0.1:80
OLD=admin
NEW=Vs-9hT3mK7qXw2Lp5Nc8Rz4
jar=$(mktemp)
out=$(mktemp)
trap 'rm -f "$jar" "$out"' EXIT
me() {
  curl -s -u "admin:$1" -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","method":"getMe","id":1}' "$URL/jsonrpc.php" | grep -q '"role":"app-admin"'
}
csrf() {
  sed -n 's/.*name="csrf_token" value="\([0-9a-f]*\)".*/\1/p' "$out" | head -n 1
}
i=0
until curl -s "$URL/healthcheck.php" | grep -q '"status":200'; do
  i=$((i + 1)); [ "$i" -lt 30 ] || { echo "kanboard not ready" >&2; exit 1; }
  sleep 2
done
if [ "$1" = "change-password" ]; then
  if ! me "$NEW"; then
    curl -s -c "$jar" -o "$out" "$URL/login"
    curl -s -b "$jar" -c "$jar" -o /dev/null \
      --data "username=admin&password=$OLD&csrf_token=$(csrf)" "$URL/?controller=AuthController&action=check"
    curl -s -b "$jar" -c "$jar" -o "$out" "$URL/user/1/password"
    curl -s -b "$jar" -c "$jar" -o /dev/null \
      --data "id=1&current_password=$OLD&password=$NEW&confirmation=$NEW&csrf_token=$(csrf)" \
      "$URL/?controller=UserCredentialController&action=savePassword&user_id=1"
    me "$NEW" || { echo "could not change the admin password" >&2; exit 1; }
  fi
else
  me "$OLD" || { echo "the shipped admin account does not log in" >&2; exit 1; }
fi
echo seeded
