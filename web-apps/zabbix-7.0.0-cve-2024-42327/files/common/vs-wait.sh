#!/bin/sh
i=0
until curl -s -H 'Content-Type: application/json-rpc' \
    -d '{"jsonrpc":"2.0","method":"user.login","params":{"username":"Admin","password":"zabbix"},"id":1}' \
    http://127.0.0.1:8080/api_jsonrpc.php | grep -q '"result"'; do
  i=$((i + 1)); [ "$i" -lt 45 ] || { echo "still waiting for the schema"; exit 0; }
  sleep 2
done
echo ready
