#!/bin/sh
# Usage: vs-login-probe.sh <password>
# Signs in to the API as Admin with the given password and prints what that
# session is allowed to do. The only write is one global macro, deleted again.
API=http://127.0.0.1:8080/api_jsonrpc.php
call() {
  curl -s -H 'Content-Type: application/json-rpc' ${2:+-H "Authorization: Bearer $2"} -d "$1" "$API"
}
err() {
  printf '%s' "$1" | sed -n 's/.*"data":"\([^"]*\)".*/\1/p' | sed 's/\\//g'
}
r=$(call '{"jsonrpc":"2.0","method":"user.login","params":{"username":"Admin","password":"'"$1"'"},"id":1}')
tok=$(printf '%s' "$r" | sed -n 's/.*"result":"\([0-9a-f]\{32\}\)".*/\1/p')
if [ -z "$tok" ]; then
  echo "login: rejected ($(err "$r"))"
  exit 0
fi
echo "login: accepted"
r=$(call '{"jsonrpc":"2.0","method":"user.get","params":{"output":["userid","username"],"selectRole":["name","type"],"userids":["1"]},"id":2}' "$tok")
echo "role: $(printf '%s' "$r" | sed -n 's/.*"username":"\([^"]*\)".*"role":{[^}]*"name":"\([^"]*\)","type":"\([0-9]*\)".*/\1 = \2 (type \3)/p')"
r=$(call '{"jsonrpc":"2.0","method":"authentication.get","params":{"output":["authentication_type","passwd_min_length"]},"id":3}' "$tok")
if printf '%s' "$r" | grep -q '"result":{"authentication_type":"[0-9]*"'; then echo "authentication settings: readable"; else echo "authentication settings: refused ($(err "$r"))"; fi
r=$(call '{"jsonrpc":"2.0","method":"usermacro.createglobal","params":{"macro":"{$VS_PROBE}","value":"vs-probe"},"id":4}' "$tok")
mid=$(printf '%s' "$r" | sed -n 's/.*"globalmacroids":\["\([0-9]*\)"\].*/\1/p')
if [ -n "$mid" ]; then
  echo "global macro: created"
  r=$(call '{"jsonrpc":"2.0","method":"usermacro.deleteglobal","params":["'"$mid"'"],"id":5}' "$tok")
  if printf '%s' "$r" | grep -q '"globalmacroids":\["'"$mid"'"\]'; then echo "global macro: deleted"; else echo "global macro: not deleted ($(err "$r"))"; fi
else
  echo "global macro: refused ($(err "$r"))"
fi
r=$(call '{"jsonrpc":"2.0","method":"usermacro.get","params":{"globalmacro":true,"output":["macro"],"filter":{"macro":"{$VS_PROBE}"}},"id":6}' "$tok")
if printf '%s' "$r" | grep -q '"result":\[\]'; then echo "global macro: none left"; else echo "global macro: still present"; fi
call '{"jsonrpc":"2.0","method":"user.logout","params":[],"id":7}' "$tok" >/dev/null
