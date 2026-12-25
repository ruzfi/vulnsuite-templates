#!/bin/sh
# Waits until the REST API accepts the shipped admin / admin pair. Called with
# "change-password" it then replaces that password once, through the REST call
# for the users resource. Nothing else is touched.
B=http://127.0.0.1:8980/opennms
NEW='Vs-6nR3wT8qK5zLm2Hx'

i=0
while :; do
  code=$(curl -s -o /dev/null -w '%{http_code}' -u admin:admin "$B/rest/whoami")
  [ "$code" = 200 ] && break
  i=$((i + 1))
  if [ "$i" -ge 40 ]; then
    echo "seed: REST API did not accept admin / admin (last status $code)" >&2
    exit 1
  fi
  sleep 2
done
echo "seed: admin / admin accepted"

[ "$1" = change-password ] || exit 0

code=$(curl -s -o /dev/null -w '%{http_code}' -u admin:admin -X PUT \
  --data-urlencode "password=$NEW" -d hashPassword=true "$B/rest/users/admin")
if [ "$code" != 204 ]; then
  echo "seed: password change answered $code" >&2
  exit 1
fi
code=$(curl -s -o /dev/null -w '%{http_code}' -u "admin:$NEW" "$B/rest/whoami")
if [ "$code" != 200 ]; then
  echo "seed: changed password not accepted ($code)" >&2
  exit 1
fi
echo "seed: admin password changed"
