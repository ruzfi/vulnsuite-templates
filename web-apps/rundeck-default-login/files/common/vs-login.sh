#!/bin/sh
# Usage: vs-login.sh wait | vs-login.sh <user> <password>
# "wait" returns once the login endpoint answers. Otherwise it logs in through
# /j_security_check, keeps the session cookie and prints where the login
# redirects to and what three API reads answer for that session.
B=http://127.0.0.1:4440

if [ "$1" = "wait" ]; then
  i=0
  until [ "$(curl -s -o /dev/null -m 5 -w '%{http_code}' -d 'j_username=vs-none&j_password=vs-none' "$B/j_security_check")" = 302 ]; do
    i=$((i + 1))
    if [ "$i" -ge 120 ]; then
      echo "rundeck is not up" >&2
      exit 1
    fi
    sleep 3
  done
  exit 0
fi

j=$(mktemp)
trap 'rm -f "$j"' EXIT
api() { curl -s -m 20 -b "$j" -c "$j" -H 'Accept: application/json' -w ' [%{http_code}]\n' "$B$1"; }

printf 'login: '
curl -s -m 20 -o /dev/null -c "$j" -w '%{redirect_url}\n' \
  --data-urlencode "j_username=$1" --data-urlencode "j_password=$2" "$B/j_security_check"
printf 'user/info: '
api /api/21/user/info
printf 'system/acl: '
api /api/14/system/acl/
printf 'user/list: '
api /api/21/user/list
