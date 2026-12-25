#!/bin/sh
# Seeds one collection with one canary object through the REST API over
# loopback with the image's own busybox wget. Sends the API key when the
# state passes one as the first argument.
set -e
api=http://127.0.0.1:8080/v1
post() {
  if [ -n "$key" ]; then
    wget -q -O - --header "Content-Type: application/json" --header "Authorization: Bearer $key" --post-data "$2" "$api$1"
  else
    wget -q -O - --header "Content-Type: application/json" --post-data "$2" "$api$1"
  fi
}
key="$1"
i=0
until wget -q -O /dev/null "$api/.well-known/ready"; do
  i=$((i + 1))
  [ "$i" -lt 60 ] || { echo "weaviate not ready" >&2; exit 1; }
  sleep 1
done
post /schema '{"class":"VsCanary","vectorizer":"none","properties":[{"name":"source","dataType":["text"]},{"name":"token","dataType":["text"]}]}' >/dev/null
post /objects '{"class":"VsCanary","id":"5a1c0e2f-7b3d-4c68-9e14-2f8a6d0b9c31","properties":{"source":"seed","token":"vs-canary-8d2f5b7e1a94"}}' >/dev/null
post /graphql '{"query":"{ Get { VsCanary { token } } }"}' | grep -q 'vs-canary-8d2f5b7e1a94'
