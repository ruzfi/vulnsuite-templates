#!/bin/sh
# Usage: vs-probe.sh <password>
# Shows that the API wants a token, tries a token signed offline with the
# signing secret the release ships, then logs in as root with the given
# password and, when a token is issued, reads three things with it. Reads only.
b=http://127.0.0.1:38080/api/dev
code() { curl -s -m 20 -o /dev/null -w '%{http_code}' "$@"; }
get() { curl -s -m 20 -w ' [%{http_code}]' "$@"; }

echo "release: $(unzip -p /app.jar META-INF/MANIFEST.MF | sed -n 's/^Implementation-Version: \([0-9.]*\).*/\1/p')"
echo "applications without token: $(code "$b/applications")"
echo "applications with a garbage token: $(code -H 'Authorization: vs.not.a-token' "$b/applications")"

f="$(python3 - <<'PY'
import base64, hashlib, hmac, json, time
def enc(x):
    return base64.urlsafe_b64encode(x).rstrip(b"=")
key = base64.b64decode("86295dd0c4ef69a1036b0b0c15158d77")
now = int(time.time())
head = enc(json.dumps({"alg": "HS512"}, separators=(",", ":")).encode())
body = enc(json.dumps({"exp": now + 600, "sub": "root", "iat": now}, separators=(",", ":")).encode())
sig = enc(hmac.new(key, head + b"." + body, hashlib.sha512).digest())
print((head + b"." + body + b"." + sig).decode())
PY
)"
echo "applications with a token signed offline with the shipped secret: $(get -H "Authorization: $f" "$b/applications")"

t="$(curl -s -m 20 -w '\n%{http_code}' "$b/user/login?userName=root&password=$1")"
s="$(printf '%s' "$t" | tail -n 1)"
t="$(printf '%s' "$t" | sed -n '1p')"
if [ "$s" != 200 ] || [ -z "$t" ]; then echo "login root: refused: $s"; exit 0; fi
echo "login root: token issued"
echo "applications: $(get -H "Authorization: $t" "$b/applications")"
echo "services: $(get -H "Authorization: $t" "$b/services")"
echo "override rules: $(get -H "Authorization: $t" "$b/rules/override?service=*")"
