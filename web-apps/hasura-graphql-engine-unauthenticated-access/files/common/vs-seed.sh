#!/bin/sh
set -eu

base=http://127.0.0.1:8080
secret="${HASURA_GRAPHQL_ADMIN_SECRET:-}"

call() {
  if [ -n "$secret" ]; then
    curl -sS -m 20 -H 'Content-Type: application/json' -H "x-hasura-admin-secret: $secret" -d "$2" "$base$1"
  else
    curl -sS -m 20 -H 'Content-Type: application/json' -d "$2" "$base$1"
  fi
}

i=0
until curl -fsS -m 5 "$base/healthz" >/dev/null 2>&1; do
  i=$((i + 1))
  [ "$i" -lt 120 ] || { echo "graphql-engine not ready" >&2; exit 1; }
  sleep 1
done

sql="CREATE TABLE IF NOT EXISTS public.vs_marker (id integer PRIMARY KEY, token text NOT NULL); INSERT INTO public.vs_marker (id, token) VALUES (1, 'vs-canary-4e8b17d2c9a3') ON CONFLICT (id) DO NOTHING;"
out=$(call /v2/query "{\"type\":\"run_sql\",\"args\":{\"source\":\"default\",\"sql\":\"$sql\"}}")
echo "$out" | grep -q '"result_type":"CommandOk"' || { echo "seed sql failed: $out" >&2; exit 1; }

out=$(call /v1/metadata '{"type":"pg_track_table","args":{"source":"default","table":{"schema":"public","name":"vs_marker"}}}')
echo "$out" | grep -Eq '"message":"success"|already-tracked' || { echo "track failed: $out" >&2; exit 1; }

echo seeded
