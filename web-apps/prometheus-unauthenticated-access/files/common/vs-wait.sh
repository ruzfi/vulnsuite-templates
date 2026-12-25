#!/bin/sh
# Wait until the first scrape of both jobs is stored, so the verify probes
# read real samples. $1 is an optional user:password for the patched state.
url="http://${1:+$1@}127.0.0.1:9090/api/v1/query?query=up"
i=0
while [ "$i" -lt 60 ]; do
  out=$(wget -q -T 3 -O - "$url" 2>/dev/null)
  case "$out" in
    *'"job":"billing-exporter"'*'"job":"prometheus"'*|*'"job":"prometheus"'*'"job":"billing-exporter"'*) exit 0 ;;
  esac
  i=$((i + 1))
  sleep 1
done
echo "prometheus did not store a first scrape in time" >&2
exit 1
