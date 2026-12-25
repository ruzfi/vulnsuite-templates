#!/bin/sh
IP=$(hostname -i | awk '{print $1}')
R="https://$IP:4848/management/domain"
APP="http://$IP:8080/vsprobe/index.txt"
D=$(mktemp -d /tmp/vsprobe.XXXXXX)
O="$D/out"
trap 'rm -rf "$D"' EXIT

code() { curl -sk -m 60 -o "$O" -w '%{http_code}' -H 'Accept: application/json' -H 'X-Requested-By: vulnsuite' "$@"; }
msg() { m=$(sed -n 's/.*"exit_code":"\([A-Z]*\)".*/\1/p' "$O" | head -n 1); echo "${m:-none}"; }
ver() { v=$(sed -n 's/.*"version-number":"\([^"]*\)".*/\1/p' "$O" | head -n 1); echo "${v:-none}"; }
body() { b=$(head -c 64 "$O" | tr -d '\r\n'); echo "${b:-none}"; }
apps() { if grep -q '"vsprobe"' "$O"; then echo present; else echo absent; fi; }

mkdir "$D/war"
echo "vs-glassfish-deploy-marker-1337" > "$D/war/index.txt"
(cd "$D/war" && jar cf "$D/vsprobe.war" index.txt)

PW=$(sed -n 's/^AS_ADMIN_PASSWORD=//p' /password.txt)

a=$(code "$R/version")
b=$(code -u 'admin:vs-wrong' "$R/version")
c=$(code -u 'admin:' "$R/version")
echo "remote: nocred=$a wrong=$b empty=$c"

a=$(code -u 'admin:admin' "$R/version"); v=$(ver)
b=$(code -u 'admin:admin' "$R/applications/application")
echo "remote admin/admin: version=$a [$v] list=$b"

a=$(code -u 'admin:admin' -F "id=@$D/vsprobe.war" -F 'name=vsprobe' -F 'contextroot=vsprobe' "$R/applications/application")
echo "remote admin/admin: deploy=$a [$(msg)]"

a=$(curl -s -m 60 -o "$O" -w '%{http_code}' "$APP")
if [ "$a" = 200 ]; then m=$(body); else m=none; fi
echo "remote: marker=$a [$m]"

a=$(code -u 'admin:admin' -X DELETE "$R/applications/application/vsprobe")
echo "remote admin/admin: undeploy=$a [$(msg)]"

a=$(curl -s -m 60 -o "$O" -w '%{http_code}' "$APP")
echo "remote: marker-after=$a"

a=$(code -u "admin:$PW" "$R/version"); v=$(ver)
b=$(code -u "admin:$PW" "$R/applications/application")
echo "configured password: version=$a [$v] list=$b vsprobe=$(apps)"
