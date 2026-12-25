#!/bin/sh
# PID 1 for the container. vsftpd's standalone listener assumes every child it
# reaps is a session it started; as PID 1 it would also be handed orphaned
# processes. This shell takes that role and passes the stop signal on.
/usr/sbin/vsftpd /etc/vsftpd.conf &
pid=$!
trap 'kill "$pid" 2>/dev/null; exit 0' TERM INT
while kill -0 "$pid" 2>/dev/null; do
  wait "$pid"
done
