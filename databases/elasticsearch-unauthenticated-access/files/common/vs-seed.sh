#!/bin/bash
# Seed step, run inside the target container once it accepts connections.
# Waits for the node to answer, then creates the index "vsdemo" with one
# canary document. Uses the elastic user when the state has a password.
url=http://127.0.0.1:9200
auth=()
if [ -n "$ELASTIC_PASSWORD" ]; then
  auth=(-u "elastic:$ELASTIC_PASSWORD")
fi

ready=no
for _ in $(seq 1 180); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$url/_cluster/health?wait_for_status=yellow&timeout=1s")
  if [ "$code" = 200 ]; then
    ready=yes
    break
  fi
  sleep 1
done
[ "$ready" = yes ] || { echo "seed: node not ready"; exit 1; }

code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$url/vsdemo")
if [ "$code" != 200 ]; then
  curl -fsS -o /dev/null "${auth[@]}" -X PUT -H 'Content-Type: application/json' "$url/vsdemo" \
    -d '{"settings":{"number_of_shards":1,"number_of_replicas":0}}' || exit 1
fi
curl -fsS -o /dev/null "${auth[@]}" -X PUT -H 'Content-Type: application/json' "$url/vsdemo/_doc/vs-canary?refresh=true" \
  -d '{"token":"vs-canary-3e8a51c7d04b","note":"seeded at first start"}' || exit 1
echo "seed: ok"
