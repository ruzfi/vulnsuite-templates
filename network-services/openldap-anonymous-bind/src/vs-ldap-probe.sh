#!/bin/sh
# Drives the stock OpenLDAP client against the server on 127.0.0.1:389 and
# prints what it got: one line for the bind and search result, then one line
# per person entry under ou=people (uid, mail and employeeNumber), then how
# many userPassword values came back. With no argument the client binds
# anonymously (simple bind, empty DN and password); with a DN it binds as
# that entry with the password in $VS_LDAP_PASSWORD.
dn="$1"
if [ -n "$dn" ]; then
  who="$dn"
  set -- -D "$dn" -w "$VS_LDAP_PASSWORD"
else
  who="anonymous"
  set --
fi

out="$(ldapsearch -x -H ldap://127.0.0.1:389 -o nettimeout=5 -o ldif_wrap=no -LLL "$@" \
  -b ou=people,dc=example,dc=org -s one '(objectClass=inetOrgPerson)' \
  uid mail employeeNumber userPassword 2>&1)"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "search as $who: refused (rc $rc: $(printf '%s\n' "$out" | sed 's/^[[:space:]]*//' | tr '\n' ' ' | sed 's/ *$//'))"
  exit 0
fi
echo "search as $who: ok"
printf '%s\n\n' "$out" | awk '
  /^uid: /            { uid = $2 }
  /^mail: /           { mail = $2 }
  /^employeeNumber: / { num = $2 }
  /^$/ { if (uid != "") print "entry: " uid " " mail " " num; uid = mail = num = "" }
' | sort
echo "userPassword values: $(printf '%s\n' "$out" | grep -c '^userPassword:')"
exit 0
