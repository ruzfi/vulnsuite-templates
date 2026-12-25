#!/bin/sh
# Usage: vs-login.sh <user> <password>
# Reads the caller's own user record from the RPC servlet with HTTP Basic,
# then logs in through the web form, keeps the session and requests the
# users page, which only an administrator is shown. Read only.
B=http://127.0.0.1:8080
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

code="$(curl -s -o "$T/rpc" -w '%{http_code}' -u "$1:$2" "$B/rpc/?req=GET_USER")"
rec="$(grep -o '"username":"[^"]*"' "$T/rpc" | head -n 1) $(grep -o '"canAdmin":[a-z]*' "$T/rpc" | head -n 1)"
[ "$code" = 200 ] || rec=none
echo "rpc user: $code [$rec]"

curl -s -c "$T/jar" -o /dev/null "$B/"
curl -s -b "$T/jar" -c "$T/jar" -D "$T/hdr" -o /dev/null \
  --data-urlencode "wicket:bookmarkablePage=:com.gitblit.wicket.pages.MyDashboardPage" \
  --data-urlencode "id1_hf_0=" \
  --data-urlencode "username=$1" \
  --data-urlencode "password=$2" \
  "$B/?wicket:interface=:0:userPanel:loginForm::IFormSubmitListener::"
loc="$(tr -d '\r' < "$T/hdr" | sed -n 's/^Location: http:\/\/[^/]*//p' | head -n 1)"
echo "form login: ${loc:-none}"

code="$(curl -s -b "$T/jar" -o "$T/users" -w '%{http_code}' "$B/users/")"
if grep -q 'pages\.EditUserPage&amp;user=admin' "$T/users"; then page="user list"; else page=none; fi
echo "users page: $code [$page]"
