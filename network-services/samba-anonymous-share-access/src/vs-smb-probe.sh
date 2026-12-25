#!/bin/sh
# Drives the stock smbclient against the server on 127.0.0.1:445 and prints
# one line per step: enumerate the shares, list vs-share, read the canary,
# then write a small file, read it back and delete it. With no argument the
# client sends no credentials (an anonymous session); with a user name it logs
# in as that user with the password in $VS_SMB_PASSWORD. A user name the
# server does not know, with an empty password, is the other common way to
# ask for guest access.
user="$1"
if [ -n "$user" ]; then
  auth="$user%$VS_SMB_PASSWORD"
else
  auth="%"
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
name="vs-probe-$$.txt"
body="vs-probe-write-$$"

status() {
  s="$(printf '%s\n' "$1" | grep -o 'NT_STATUS_[A-Z_]*' | head -n 1)"
  echo "${s:-error}"
}

share() {
  smbclient //127.0.0.1/vs-share -U "$auth" -t 10 -c "$1" 2>&1
}

if out="$(smbclient -L 127.0.0.1 -U "$auth" -g -t 10 2>&1)"; then
  echo "shares: $(printf '%s\n' "$out" | sed -n 's/^Disk|\([^|]*\)|.*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "shares: denied ($(status "$out"))"
fi

if out="$(share 'ls')" && ! printf '%s\n' "$out" | grep -q 'NT_STATUS_'; then
  echo "list: $(printf '%s\n' "$out" | awk '$2 ~ /^[AN]+$/ {print $1}' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "list: denied ($(status "$out"))"
fi

if out="$(share "get vs-canary.txt $tmp/canary")" && [ -s "$tmp/canary" ]; then
  echo "read: $(cat "$tmp/canary")"
else
  echo "read: denied ($(status "$out"))"
fi

printf '%s\n' "$body" > "$tmp/up"
if out="$(share "put $tmp/up $name; get $name $tmp/down; rm $name")" \
   && [ "$(cat "$tmp/down" 2>/dev/null)" = "$body" ]; then
  if [ -e "/srv/vs-share/$name" ]; then
    echo "write: ok, cleanup failed"
  else
    echo "write: ok ($(wc -c < "$tmp/down" | tr -d ' ') bytes written, read back and deleted)"
  fi
else
  echo "write: denied ($(status "$out"))"
fi
exit 0
