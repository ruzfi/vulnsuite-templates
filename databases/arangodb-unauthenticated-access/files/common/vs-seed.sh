#!/bin/sh
# Seeds one database with one canary document through the image's own
# arangosh over loopback. Uses the root password when the state sets one.
set -e
if [ -n "$ARANGO_ROOT_PASSWORD" ]; then
  set -- --server.password "$ARANGO_ROOT_PASSWORD"
else
  set -- --server.authentication false
fi
arangosh --server.endpoint tcp://127.0.0.1:8529 --server.username root "$@" \
  --javascript.execute-string '
    if (db._databases().indexOf("vsdemo") === -1) { db._createDatabase("vsdemo"); }
    db._useDatabase("vsdemo");
    if (!db._collection("canary")) { db._create("canary"); }
    if (!db.canary.exists("marker")) {
      db.canary.insert({ _key: "marker", source: "seed", token: "vs-canary-6c1e8f3a9d27" });
    }
    if (db.canary.document("marker").token !== "vs-canary-6c1e8f3a9d27") { throw "seed check failed"; }
  ' >/dev/null
