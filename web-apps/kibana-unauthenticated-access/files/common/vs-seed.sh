#!/bin/bash
# Seed step, run inside the Kibana container once its port accepts connections.
# Waits for the Elasticsearch sidecar, gives kibana_system its password when
# the state has security on, creates the index "vsdemo" with one canary
# document, then waits for Kibana to finish starting.
es=http://elasticsearch:9200
kb=http://127.0.0.1:5601
auth=()
if [ -n "$VS_ELASTIC_PASSWORD" ]; then
  auth=(-u "elastic:$VS_ELASTIC_PASSWORD")
fi

ready=no
for _ in $(seq 1 240); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$es/_cluster/health?wait_for_status=yellow&timeout=1s")
  if [ "$code" = 200 ]; then
    ready=yes
    break
  fi
  sleep 1
done
[ "$ready" = yes ] || { echo "seed: elasticsearch not ready"; exit 1; }

if [ -n "$VS_ELASTIC_PASSWORD" ]; then
  curl -fsS -o /dev/null "${auth[@]}" -X POST -H 'Content-Type: application/json' \
    "$es/_security/user/kibana_system/_password" \
    -d "{\"password\":\"$ELASTICSEARCH_PASSWORD\"}" || exit 1
fi

code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$es/vsdemo")
if [ "$code" != 200 ]; then
  curl -fsS -o /dev/null "${auth[@]}" -X PUT -H 'Content-Type: application/json' "$es/vsdemo" \
    -d '{"settings":{"number_of_shards":1,"number_of_replicas":0}}' || exit 1
fi
curl -fsS -o /dev/null "${auth[@]}" -X PUT -H 'Content-Type: application/json' "$es/vsdemo/_doc/vs-canary?refresh=true" \
  -d '{"token":"vs-canary-6b1f9d2e47a0","note":"seeded at first start"}' || exit 1

ready=no
for _ in $(seq 1 420); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$kb/api/status")
  if [ "$code" = 200 ]; then
    ready=yes
    break
  fi
  sleep 1
done
[ "$ready" = yes ] || { echo "seed: kibana not ready"; exit 1; }
echo "seed: ok"
