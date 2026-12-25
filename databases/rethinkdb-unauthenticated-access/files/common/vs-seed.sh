#!/bin/bash
# Seeds the database vsdemo with the table canary and one marker document,
# over loopback with the image's own perl. Usage: vs-seed.sh [admin-password]
password="${1:-}"
for _ in $(seq 1 60); do
  /usr/local/bin/vs-reql 127.0.0.1 "$password" >/dev/null 2>&1 && break
  sleep 1
done
out=$(/usr/local/bin/vs-reql 127.0.0.1 "$password" \
  '[1,[57,["vsdemo"]],{}]' \
  '[1,[60,[[14,["vsdemo"]],"canary"]],{}]' \
  '[1,[56,[[15,[[14,["vsdemo"]],"canary"]],{"id":1,"source":"seed","token":"vs-canary-b7e2c94d1f06"}]],{}]')
echo "$out"
echo "$out" | grep -q '"inserted":1'
