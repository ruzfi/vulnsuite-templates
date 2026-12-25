#!/bin/sh
# Waits until the task queue is empty (Meilisearch applies every write
# asynchronously). Reads the queue over loopback, with the master key when the
# state sets one. Changes nothing.
U=http://127.0.0.1:7700
if [ -n "$MEILI_MASTER_KEY" ]; then
  set -- -H "Authorization: Bearer $MEILI_MASTER_KEY"
else
  set --
fi
i=0
while [ "$i" -lt 120 ]; do
  if curl -fsS "$@" "$U/tasks?statuses=enqueued,processing&limit=1" | grep -q '"total":0'; then
    echo settled
    exit 0
  fi
  i=$((i + 1))
  sleep 0.5
done
echo timeout
exit 1
