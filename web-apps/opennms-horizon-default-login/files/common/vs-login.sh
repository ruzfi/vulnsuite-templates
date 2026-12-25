#!/bin/sh
# Signs in to the web interface as admin with the given password, the way a
# browser does (login page, CSRF token, form post), and reports where the
# login lands and what the session may read. Read only.
B=http://127.0.0.1:8980/opennms
J=$(mktemp)
trap 'rm -f "$J"' EXIT

t=$(curl -s -c "$J" "$B/login.jsp" | sed -n 's/.*name="_csrf" value="\([^"]*\)".*/\1/p')
loc=$(curl -s -o /dev/null -b "$J" -c "$J" -w '%{http_code} %header{location}' \
  --data-urlencode "_csrf=$t" --data-urlencode "j_username=admin" \
  --data-urlencode "j_password=$1" -d "Login=" "$B/j_spring_security_check")
echo "login: $loc" | sed 's#http://[^/]*##'
echo "whoami: $(curl -s -b "$J" -H 'Accept: application/json' -w ' [%{http_code}]' "$B/rest/whoami" | tr -d '\n')"
echo "admin page: $(curl -s -o /dev/null -b "$J" -w '%{http_code}' "$B/admin/index.jsp")"
echo "user list: $(curl -s -b "$J" -H 'Accept: application/json' "$B/rest/users" | grep -o '"user-id":"[^"]*"' | tr '\n' ' ')[$(curl -s -o /dev/null -b "$J" -w '%{http_code}' "$B/rest/users")]"
