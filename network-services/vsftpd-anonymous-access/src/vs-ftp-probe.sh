#!/bin/sh
# Drives the stock curl FTP client against the server on 127.0.0.1:21 over a
# passive data connection and prints one line per step: list /pub, then read
# the canary. With no argument the client logs in as "anonymous"; with a user
# name it logs in as that user with the password in $VS_FTP_PASSWORD.
user="$1"
if [ -n "$user" ]; then
  set -- -u "$user:$VS_FTP_PASSWORD"
else
  set -- -u "anonymous:vs-probe@example.invalid"
fi

step() {
  name="$1"; shift
  if out="$(curl -sS --max-time 10 "$@" 2>&1)"; then
    return 0
  fi
  echo "$name: denied ($(printf '%s\n' "$out" | sed -n 's/^curl: ([0-9]*) //p' | head -n 1))"
  return 1
}

if step list "$@" -l ftp://127.0.0.1/pub/; then
  echo "list: $(printf '%s\n' "$out" | tr -d '\r' | tr '\n' ' ' | sed 's/ $//')"
fi
if step read "$@" ftp://127.0.0.1/pub/vs-canary.txt; then
  echo "read: $out"
fi
exit 0
