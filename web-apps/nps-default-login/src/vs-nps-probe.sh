#!/bin/sh
# Talks to the web console over the container's own network address, never
# over loopback. Every request is a read or a login; nothing is created,
# changed or deleted.
IP=$(hostname -i | awk '{print $1}')
B="http://$IP:8080"
CONF=/opt/nps/conf/nps.conf
SHIPPED_CRYPT_KEY=1234567812345678
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

case "$IP" in 127.*|"") echo "target: non-loopback no" ;; *) echo "target: non-loopback yes" ;; esac

conf() { sed -n "s/^$1 *= *//p" "$CONF" | head -n 1; }
md5() { printf %s "$1" | md5sum | cut -d' ' -f1; }
code() { curl -s -m 20 -o "$W/b" -D "$W/h" -w '%{http_code}' "$@"; }
loc() { tr -d '\r' < "$W/h" | sed -n 's/^Location: //p' | head -n 1; }
field() { tr -d '\n' < "$W/b" | sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\).*/\1/p"; }
clients() {
  c=$(code "$@" -d 'search=&order=asc&offset=0&limit=10' "$B/client/list")
  if [ "$c" = 200 ]; then echo "$c [total $(field total), $(field Remark), VerifyKey $(field VerifyKey)]"; else echo "$c [$(loc)]"; fi
}
tunnels() {
  c=$(code "$@" -d 'offset=0&limit=10&type=socks5&client_id=&search=' "$B/index/gettunnel")
  if [ "$c" = 200 ]; then echo "$c [total $(field total), $(field Mode) $(field Port)]"; else echo "$c [$(loc)]"; fi
}
login() {
  rm -f "$W/c"
  c=$(code -c "$W/c" --data-urlencode "username=$1" --data-urlencode "password=$2" "$B/login/verify")
  echo "$c [status $(field status), $(field msg)]"
}
session() {
  echo "$1: login=$(login admin "$2")"
  echo "$1: dashboard=$(code -b "$W/c" "$B/index/index") client list=$(clients -b "$W/c") tunnel list=$(tunnels -b "$W/c")"
}
api() {
  t=$2
  echo "$1: client list=$(clients -d "auth_key=$(md5 "$3$t")&timestamp=$t") tunnel list=$(tunnels -d "auth_key=$(md5 "$3$t")&timestamp=$t")"
}

echo "no session: client list=$(clients) tunnel list=$(tunnels)"
echo "admin wrong password: login=$(login admin vs-wrong)"
session "admin default password" 123

now=$(date +%s)
api "no session, auth_key of an empty key, timestamp an hour old" $((now - 3600)) ""
api "no session, auth_key of an empty key" "$now" ""

code "$B/auth/getauthkey" >/dev/null
hex=$(printf %s "$SHIPPED_CRYPT_KEY" | od -An -tx1 | tr -d ' \n')
if perl -e 'print pack("H*", shift)' "$(field crypt_auth_key)" | openssl enc -d -aes-128-cbc -K "$hex" -iv "$hex" > "$W/k" 2>/dev/null; then
  k=$(cat "$W/k")
  if [ -z "$k" ]; then d="an empty key"; else d="a key"; fi
  echo "getauthkey with the shipped auth_crypt_key: decrypts to $d"
  api "no session, auth_key of the decrypted key" "$(date +%s)" "$k"
else
  echo "getauthkey with the shipped auth_crypt_key: does not decrypt"
fi

p=$(conf web_password)
if [ "$p" = 123 ]; then k=default; else k=changed; fi
session "admin configured password ($k)" "$p"
a=$(conf auth_key)
if [ -z "$a" ]; then k=unset; else k=set; fi
api "no session, auth_key of the configured key ($k)" "$(date +%s)" "$a"
