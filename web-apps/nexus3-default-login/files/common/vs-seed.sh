#!/bin/sh
# Usage: vs-seed.sh [change-password]
# Waits until Nexus answers on its REST API. With "change-password" it then
# changes the password of the built-in administrator from the shipped value
# with a one-off script through the script API, and removes that script.
API=http://127.0.0.1:8081/service/rest/v1
OLD=admin123
NEW=Vs-7nK3pW9xQ2mZ5tR8cL4h

code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

i=0
until [ "$(code "$API/repositories")" = 200 ]; do
  i=$((i + 1))
  if [ "$i" -ge 120 ]; then
    echo "nexus is not up" >&2
    exit 1
  fi
  sleep 5
done

if [ "$1" = "change-password" ] && [ "$(code -u "admin:$NEW" "$API/script")" != 200 ]; then
  c=$(code -u "admin:$OLD" -H 'Content-Type: application/json' \
    -d '{"name":"vs-admin-password","type":"groovy","content":"security.securitySystem.changePassword(\"admin\", args)"}' \
    "$API/script")
  [ "$c" = 204 ] || { echo "could not store the password script: HTTP $c" >&2; exit 1; }
  c=$(code -u "admin:$OLD" -H 'Content-Type: text/plain' -d "$NEW" "$API/script/vs-admin-password/run")
  [ "$c" = 200 ] || { echo "could not change the admin password: HTTP $c" >&2; exit 1; }
  c=$(code -u "admin:$NEW" -X DELETE "$API/script/vs-admin-password")
  [ "$c" = 204 ] || { echo "could not remove the password script: HTTP $c" >&2; exit 1; }
fi
echo seeded
