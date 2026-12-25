#!/bin/sh
set -e

tries=0
until nc -z mongo 27017 2>/dev/null; do
  tries=$((tries + 1))
  if [ "$tries" -ge 120 ]; then
    echo "mongo at mongo:27017 not reachable" >&2
    exit 1
  fi
  sleep 1
done

cd /yapi/vendors
if [ ! -e /yapi/init.lock ]; then
  node server/install.js || echo "install.js did not finish cleanly (already installed?)" >&2
fi

exec node server/app.js
