#!/bin/bash
# Seed step, run inside the target container once the port is open.
# Usage: vs-seed.sh <root password>
# Waits for taosd behind taosAdapter, then creates the database "vsdemo"
# with one canary row through the REST API over loopback.
url=http://127.0.0.1:6041/rest/sql
sql() { curl -s -m 20 -u "root:$1" -d "$2" "$url"; }

ready=no
for _ in $(seq 1 120); do
  if sql "$1" 'select server_version()' | grep -q '"code":0,'; then
    ready=yes
    break
  fi
  sleep 1
done
[ "$ready" = yes ] || { echo "seed: server not ready"; exit 1; }

for q in \
  'create database if not exists vsdemo vgroups 1' \
  'create table if not exists vsdemo.canary (ts timestamp, token varchar(64))' \
  "insert into vsdemo.canary values (1700000000000, 'vs-canary-4d8a1f6c2b93')"; do
  sql "$1" "$q" | grep -q '"code":0,' || { echo "seed: failed: $q"; exit 1; }
done
sql "$1" 'select token from vsdemo.canary' | grep -q vs-canary-4d8a1f6c2b93 || { echo "seed: canary not readable"; exit 1; }
echo "seed: ok"
