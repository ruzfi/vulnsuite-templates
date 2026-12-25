#!/bin/sh
# Verify probe, run inside the target container. It talks to Tiny File Manager
# over the container's own network address, never over loopback.
# Usage: vs-login-probe.sh [configured-admin-password]
# Signs in as admin with a wrong password, as admin and as user with the
# passwords the release ships and, when given, as admin with the configured
# password. Every session that is accepted lists the served directory. The
# default admin session also creates and deletes one empty file, the default
# user session shows that the same request is ignored for a read-only account.
ip=$(hostname -i | awk '{print $1}')
case "$ip" in
  ""|127.*) echo "target: non-loopback no"; exit 1 ;;
esac
echo "target: non-loopback yes"
url="http://$ip:80"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
jar="$dir/jar"
out="$dir/out"

page() {
  code=$(curl -s -b "$jar" -c "$jar" -o "$out" -w '%{http_code}' "$url/?p=")
}

listed() {
  page
  if grep -q "<td data-sort=$1>" "$out"; then echo yes; else echo no; fi
}

state() {
  page
  if grep -q 'name="fm_pwd"' "$out"; then
    echo "$code login form, marker listed=$(listed "$marker")"
  else
    echo "$code file list, marker listed=$(listed "$marker")"
  fi
}

login() {
  rm -f "$jar"
  page
  token=$(grep -o 'name="token" value="[a-f0-9]*"' "$out" | head -n 1 | sed 's/.*value="//; s/"//')
  lcode=$(curl -s -b "$jar" -c "$jar" -o "$out" -w '%{http_code}' \
    --data-urlencode "fm_usr=$1" --data-urlencode "fm_pwd=$2" --data-urlencode "token=$token" "$url/")
  page
  msg=$(grep -o 'You are logged in\|Login failed. Invalid username or password' "$out" | head -n 1)
  res="login=$lcode [$msg] then $(state)"
}

post() {
  curl -s -b "$jar" -c "$jar" -o /dev/null -w '%{http_code}' --data-urlencode "token=$token" "$@"
}

write_test() {
  c1=$(post --data-urlencode newfilename=vs-probe.txt --data-urlencode newfile=file "$url/?p=")
  l1=$(listed vs-probe.txt)
  c2=$(post "$url/?p=&del=vs-probe.txt")
  echo "create=$c1 listed=$l1 delete=$c2 listed=$(listed vs-probe.txt)"
}

marker=vs-marker-9d3f1a6c52e8.txt
rm -f "$jar"
echo "no session: $(state)"
login admin vs-wrong
echo "admin wrong password: $res"
login admin 'admin@123'
echo "admin default password: $res"
case "$res" in *"file list"*) echo "admin default password: $(write_test)" ;; esac
login user 12345
echo "user default password: $res"
case "$res" in *"file list"*) echo "user default password: $(write_test)" ;; esac
if [ -n "$1" ]; then
  login admin "$1"
  echo "admin configured password: $res"
fi
