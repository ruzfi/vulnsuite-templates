#!/bin/sh
# Seeds one collection with one canary entity through the RESTful API over
# loopback with the image's own curl. Sends the root password when the state
# passes one as the first argument.
set -e
api=http://127.0.0.1:19530/v2/vectordb
pass="$1"
post() {
  if [ -n "$pass" ]; then
    curl -s -m 60 -H "Content-Type: application/json" -H "Authorization: Bearer root:$pass" -d "$2" "$api$1"
  else
    curl -s -m 60 -H "Content-Type: application/json" -d "$2" "$api$1"
  fi
}
i=0
until curl -s -f -m 3 -o /dev/null http://127.0.0.1:9091/healthz && post /collections/list '{}' | grep -q '"code":0'; do
  i=$((i + 1))
  [ "$i" -lt 120 ] || { echo "milvus not ready" >&2; exit 1; }
  sleep 1
done
post /collections/create '{"collectionName":"vs_canary","dimension":4,"params":{"consistencyLevel":"Strong"}}' | grep -q '"code":0'
post /entities/insert '{"collectionName":"vs_canary","data":[{"id":1,"vector":[0.1,0.2,0.3,0.4],"source":"seed","token":"vs-canary-9f838bb24af0"}]}' | grep -q '"insertCount":1'
post /entities/get '{"collectionName":"vs_canary","id":[1],"outputFields":["token"],"consistencyLevel":"Strong"}' | grep -q 'vs-canary-9f838bb24af0'
