#!/bin/sh
# Usage: vs-seed.sh [change-password]
# Waits until the API server answers logins. With "change-password" it then
# logs in as the shipped administrator and sets a new password for it through
# users/update, the request the user management page sends.
API=http://127.0.0.1:12345/dolphinscheduler
OLD=dolphinscheduler123
NEW=Vs-6hT3qW9zNc4Rb8Lm2

i=0
while :; do
  case "$(curl -s -m 5 -d 'userName=admin&userPassword=vs-not-the-password' "$API/login" 2>/dev/null)" in
    *'"code":10013'*) break ;;
  esac
  i=$((i + 1))
  if [ "$i" -ge 240 ]; then
    echo "dolphinscheduler is not up" >&2
    exit 1
  fi
  sleep 1
done

if [ "$1" = "change-password" ]; then
  sid="$(curl -s -m 20 -d "userName=admin&userPassword=$OLD" "$API/login" | sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p')"
  if [ -z "$sid" ]; then
    echo "could not log in with the shipped password" >&2
    exit 1
  fi
  curl -s -m 20 -b "sessionId=$sid" \
    -d "id=1&userName=admin&userPassword=$NEW&email=xxx%40qq.com&tenantId=-1&phone=&queue=&state=1" \
    "$API/users/update" | grep -q '"code":0,' || {
    echo "could not change the admin password" >&2
    exit 1
  }
fi
echo seeded
