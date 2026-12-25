#!/bin/sh
# Creates the system databases and one database with one canary document
# with the image's own curl over loopback. Uses the admin account when the
# state configures one.
base=http://127.0.0.1:5984
if [ -n "$COUCHDB_USER" ]; then
  set -- -u "$COUCHDB_USER:$COUCHDB_PASSWORD"
fi
i=0
until curl -s "$@" "$base/" | grep -q '"couchdb":"Welcome"'; do
  i=$((i + 1))
  [ $i -ge 120 ] && { echo "couchdb=not-ready"; exit 1; }
  sleep 1
done
for db in _users _replicator _global_changes vsdemo; do
  curl -s -o /dev/null "$@" -X PUT "$base/$db"
done
i=0
until curl -s "$@" "$base/_users/_design/_auth" | grep -q validate_doc_update; do
  i=$((i + 1))
  [ $i -ge 60 ] && { echo "users-db=not-ready"; exit 1; }
  sleep 1
done
curl -s -o /dev/null "$@" -X PUT -H 'Content-Type: application/json' \
  -d '{"source":"seed","token":"vs-canary-4e7a91c05d3b"}' "$base/vsdemo/canary"
curl -s "$@" "$base/vsdemo/canary" | grep -q vs-canary-4e7a91c05d3b || { echo "canary=missing"; exit 1; }
echo "seed=ok"
