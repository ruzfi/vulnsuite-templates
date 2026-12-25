#!/bin/sh
# Seed step: waits until the client has registered its proxy with the server.
# The remote port only listens once the proxy is up, so no dashboard
# credentials are needed here.
i=0
while [ "$i" -lt 150 ]; do
  if nc -z 127.0.0.1 6000 2>/dev/null; then echo "proxy registered"; exit 0; fi
  i=$((i + 1)); sleep 0.2
done
echo "proxy not registered" >&2
exit 1
