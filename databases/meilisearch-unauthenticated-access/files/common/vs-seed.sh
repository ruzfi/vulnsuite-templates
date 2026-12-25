#!/bin/sh
# Seeds one index with one canary document through the image's own curl over
# loopback, then waits for the indexing task. Uses the master key when the
# state sets one.
set -e
U=http://127.0.0.1:7700
if [ -n "$MEILI_MASTER_KEY" ]; then
  set -- -H "Authorization: Bearer $MEILI_MASTER_KEY"
else
  set --
fi
curl -fsS "$@" -X PUT -H 'Content-Type: application/json' \
  -d '[{"id":1,"source":"seed","token":"vs-canary-4e7a1c9b3f52"}]' \
  "$U/indexes/vsdemo/documents?primaryKey=id" >/dev/null
/opt/vulnsuite/vs-settle.sh >/dev/null
curl -fsS "$@" "$U/indexes/vsdemo/documents/1" | grep -q '"token":"vs-canary-4e7a1c9b3f52"'
