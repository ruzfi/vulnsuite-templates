#!/bin/sh
# Runs frps in the foreground. A small internal service and one frpc client
# start beside it; the client waits for the server's bind port first.
nc -lk -s 127.0.0.1 -p 8022 -e /opt/vs/vs-internal.sh &
(
  until nc -z 127.0.0.1 7000 2>/dev/null; do sleep 0.2; done
  while :; do
    /opt/frp/frpc -c /etc/frp/frpc.ini
    sleep 1
  done
) &
exec /opt/frp/frps -c /etc/frp/frps.ini
