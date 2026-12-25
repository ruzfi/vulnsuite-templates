#!/bin/sh
# Starts the headless X display, waits for its socket, then runs x11vnc in the
# foreground with the options in /etc/x11vnc/x11vncrc.
Xvfb :0 -screen 0 1024x768x24 -nolisten tcp &
i=0
while [ ! -S /tmp/.X11-unix/X0 ]; do
  i=$((i + 1))
  if [ "$i" -gt 100 ]; then
    echo "Xvfb did not start" >&2
    exit 1
  fi
  sleep 0.1
done
exec x11vnc -rc /etc/x11vnc/x11vncrc
