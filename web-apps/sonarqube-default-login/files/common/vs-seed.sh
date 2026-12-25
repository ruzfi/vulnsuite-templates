#!/bin/sh
# Usage: vs-seed.sh [change-password]
# Waits until SonarQube reports UP. With "change-password" it then changes the
# password of the built-in administrator from the shipped value through
# api/users/change_password.
API=http://127.0.0.1:9000/api
OLD=admin
NEW=Vs-4tQ8mZ2rLp7Xc9Hd5Kw3

i=0
while :; do
  case "$(wget -qO- "$API/system/status" 2>/dev/null)" in
    *'"status":"UP"'*) break ;;
  esac
  i=$((i + 1))
  if [ "$i" -ge 240 ]; then
    echo "sonarqube is not up" >&2
    exit 1
  fi
  sleep 1
done

if [ "$1" = "change-password" ]; then
  wget -qO- --user admin --password "$OLD" --auth-no-challenge \
    --post-data "login=admin&previousPassword=$OLD&password=$NEW" \
    "$API/users/change_password" || {
    echo "could not change the admin password" >&2
    exit 1
  }
fi
echo seeded
