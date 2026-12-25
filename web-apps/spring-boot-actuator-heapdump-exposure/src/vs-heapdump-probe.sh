#!/bin/sh
# Fetch /actuator/heapdump the way an anonymous client would and report what
# came back: the HTTP status, whether the body is an HPROF dump, and how often
# each in-memory secret occurs in it. The dump is deleted afterwards.
f="$(mktemp /tmp/vs-heapdump.XXXXXX)"
trap 'rm -f "$f"' EXIT
code="$(curl -s -o "$f" -w '%{http_code}' --max-time 60 http://127.0.0.1:8080/actuator/heapdump)"
magic=no
[ "$(head -c 12 "$f")" = "JAVA PROFILE" ] && magic=yes
db="$(grep -a -o 'vs-heapdump-db-7c1e94a2f6b03d58' "$f" | wc -l | tr -d ' ')"
api="$(grep -a -o 'vs-heapdump-api-e25b8f09a41c6d37' "$f" | wc -l | tr -d ' ')"
echo "http=$code hprof=$magic db_password_hits=$db api_key_hits=$api"
