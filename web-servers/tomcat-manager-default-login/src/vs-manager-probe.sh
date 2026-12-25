#!/bin/sh
ip=$(hostname -i | awk '{print $1}')
R="http://$ip:8080"
L="http://127.0.0.1:8080"
WEAK="tomcat:tomcat"
STRONG="tomcat:vs-Rk7pW2xQ9mLd4TzH8bNc"
WAR=/opt/vs/vsprobe.war
B=/tmp/vs-manager-probe.body

code() {
  curl -s -o "$B" -w '%{http_code}' --max-time 20 "$@"
}

first() {
  head -n 1 "$B" | tr -d '\r' | grep -E '^(OK|FAIL|vs)-? ?' || echo none
}

echo "remote: root=$(code "$R/") html-nocred=$(code "$R/manager/html") text-nocred=$(code "$R/manager/text/list") html-wrong=$(code -u tomcat:vs-wrong "$R/manager/html")"
echo "remote weak: html=$(code -u "$WEAK" "$R/manager/html") list=$(code -u "$WEAK" "$R/manager/text/list") [$(first)]"
echo "remote weak: deploy=$(code -u "$WEAK" -T "$WAR" "$R/manager/text/deploy?path=/vsprobe&update=true") [$(first)]"
echo "remote: marker=$(code "$R/vsprobe/index.txt") [$(first)]"
echo "remote weak: undeploy=$(code -u "$WEAK" "$R/manager/text/undeploy?path=/vsprobe") [$(first)]"
echo "remote: marker-after=$(code "$R/vsprobe/index.txt")"
echo "loopback: html-nocred=$(code "$L/manager/html") list-weak=$(code -u "$WEAK" "$L/manager/text/list") deploy-weak=$(code -u "$WEAK" -T "$WAR" "$L/manager/text/deploy?path=/vsprobe&update=true") undeploy-weak=$(code -u "$WEAK" "$L/manager/text/undeploy?path=/vsprobe")"
s=$(code -u "$STRONG" "$L/manager/text/list")
if grep -q '^/vsprobe:' "$B"; then p=present; else p=absent; fi
echo "loopback strong: list=$s [$(first)] vsprobe=$p"
rm -f "$B"
