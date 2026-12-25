#!/bin/sh
# Usage: vs-probe.sh <password>
# Logs in as admin with the given password and, when a session is issued,
# reads three things with it. Reads only; the session is signed out at the end.
API=http://127.0.0.1:12345/dolphinscheduler
get() { curl -s -m 20 -b "sessionId=$sid" "$API/$1"; }

r="$(curl -s -m 20 -d "userName=admin&userPassword=$1" "$API/login")"
sid="$(printf '%s' "$r" | sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p')"
if [ -z "$sid" ]; then
  echo "login: refused: $(printf '%s' "$r" | sed -n 's/.*"code":\([0-9]*\),"msg":"\([^"]*\)".*/\1 \2/p')"
  exit 0
fi
echo "login: session issued"
echo "user info without session: $(curl -s -m 20 -o /dev/null -w '%{http_code}' "$API/users/get-user-info")"
echo "user info: $(get users/get-user-info | sed -n 's/.*"data":{"id":\([0-9]*\),"userName":"\([^"]*\)".*"userType":"\([^"]*\)".*/\1 \2 \3/p')"
echo "user list: $(get 'users/list-paging?pageNo=1&pageSize=10' | sed -n 's/.*"totalList":\[{"id":\([0-9]*\),"userName":"\([^"]*\)".*"userType":"\([^"]*\)".*"total":\([0-9]*\),.*/\1 \2 \3 of \4/p')"
echo "worker groups: $(get worker-groups/all | sed -n 's/.*"data":\(\[[^]]*\]\).*/\1/p')"
echo "sign out: $(curl -s -m 20 -b "sessionId=$sid" -X POST "$API/signOut" | sed -n 's/.*"code":\([0-9]*\),"msg":"\([^"]*\)".*/\1 \2/p')"
echo "user info after sign out: $(curl -s -m 20 -o /dev/null -w '%{http_code}' -b "sessionId=$sid" "$API/users/get-user-info")"
