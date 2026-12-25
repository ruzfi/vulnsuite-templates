#!/bin/bash
# Seeds one database with one canary point through the image's own influx
# CLI over loopback. Uses the admin account when the state configures one.
set -e
auth=()
if [ -n "$INFLUXDB_ADMIN_USER" ]; then
  auth=(-username "$INFLUXDB_ADMIN_USER" -password "$INFLUXDB_ADMIN_PASSWORD")
fi
influx "${auth[@]}" -execute 'CREATE DATABASE vsdemo'
influx "${auth[@]}" -database vsdemo -precision ns \
  -execute 'INSERT canary,source=seed token="vs-canary-9b2f6d41c7e8" 1700000000000000000'
influx "${auth[@]}" -database vsdemo -execute 'SELECT token FROM canary' | grep -q vs-canary-9b2f6d41c7e8
