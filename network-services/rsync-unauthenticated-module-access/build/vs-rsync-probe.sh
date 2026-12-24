#!/bin/sh
# Drives the stock rsync client against the daemon on 127.0.0.1:873 and prints
# one line per step: list the modules, read the canary, upload a marker, check
# it on disk, remove it again. With no argument the client is anonymous; with
# a user name it authenticates with the password in $RSYNC_PASSWORD.
user="$1"
if [ -n "$user" ]; then
  url="rsync://$user@127.0.0.1/backup"
else
  url="rsync://127.0.0.1/backup"
  RSYNC_PASSWORD=""
  export RSYNC_PASSWORD
fi
marker="vs-write-probe-$$.txt"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/empty"

step() {
  name="$1"; shift
  if out="$("$@" 2>&1)"; then
    return 0
  fi
  echo "$name: denied ($(printf '%s\n' "$out" | grep -m1 '^@ERROR' || echo "exit $?"))"
  return 1
}

if out="$(rsync rsync://127.0.0.1/ 2>&1)"; then
  echo "modules: $(printf '%s\n' "$out" | awk '{print $1}' | tr '\n' ' ' | sed 's/ $//')"
else
  echo "modules: error"
fi

if step read rsync "$url/vs-canary.txt" "$work/canary"; then
  echo "read: $(cat "$work/canary")"
fi

echo "vs-marker $marker" > "$work/$marker"
if step write rsync "$work/$marker" "$url/$marker"; then
  if [ "$(cat "/srv/rsync/backup/$marker" 2>/dev/null)" = "vs-marker $marker" ]; then
    echo "write: ok (on disk, owner $(stat -c %U "/srv/rsync/backup/$marker"))"
  else
    echo "write: not on disk"
  fi
  if step remove rsync -r --delete --include="/$marker" --exclude='*' "$work/empty/" "$url/"; then
    if [ -e "/srv/rsync/backup/$marker" ]; then echo "remove: still on disk"; else echo "remove: ok"; fi
  fi
fi
[ -e "/srv/rsync/backup/$marker" ] && echo "leftover: $marker"
exit 0
