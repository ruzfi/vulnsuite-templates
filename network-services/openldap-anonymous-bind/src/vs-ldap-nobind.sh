#!/bin/bash
# Sends the search of vs-ldap-probe as the first operation of a new
# connection, with no bind request at all (the OpenLDAP client tools always
# bind first, so they cannot show this path). The request is one BER-encoded
# LDAPv3 SearchRequest: base ou=people,dc=example,dc=org, scope one, filter
# (uid=*), attributes mail and employeeNumber. Prints the result code and
# diagnostic message of the SearchResultDone, then one line per entry.
exec 3<>/dev/tcp/127.0.0.1/389 || { echo "search without bind: connect failed"; exit 0; }
printf '\x30\x4e\x02\x01\x02\x63\x49\x04\x1bou=people,dc=example,dc=org\x0a\x01\x01\x0a\x01\x00\x02\x01\x00\x02\x01\x05\x01\x01\x00\x87\x03uid\x30\x16\x04\x04mail\x04\x0eemployeeNumber' >&3
hex="$(timeout 2 cat <&3 | od -An -v -tx1 | tr -d ' \n')"
exec 3>&-

# SearchResultDone of message 2: 02 01 02 65 LL 0a 01 <code> 04 00 04 LL <text>
done_msg="${hex##*02010265}"
if [ "$done_msg" = "$hex" ] || [ "${done_msg:2:4}" != "0a01" ]; then
  echo "search without bind: no SearchResultDone (${#hex} hex digits received)"
  exit 0
fi
code=$((16#${done_msg:6:2}))
text="$(printf "$(printf '%s' "${done_msg:16}" | sed 's/../\\x&/g')")"

entries="$(printf "$(printf '%s' "$hex" | sed 's/../\\x&/g')" | tr -c '[:print:]' '\n' | awk '
  match($0, /uid=[a-z.]+,ou=people,dc=example,dc=org/) { uid = substr($0, RSTART + 4, RLENGTH - 4); sub(/,.*/, "", uid) }
  match($0, /[a-z.]+@example\.org/)                    { mail = substr($0, RSTART, RLENGTH) }
  match($0, /vs-canary-[0-9a-f]+/)                     { print "entry: " uid " " mail " " substr($0, RSTART, 18) }
' | sort)"
n=0
[ -n "$entries" ] && n="$(printf '%s\n' "$entries" | wc -l | tr -d ' ')"
echo "search without bind: resultCode $code${text:+ ($text)}, $n entries"
[ -n "$entries" ] && printf '%s\n' "$entries"
exit 0
