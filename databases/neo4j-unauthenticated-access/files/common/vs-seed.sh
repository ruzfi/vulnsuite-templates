#!/bin/bash
# Waits for Bolt and seeds one canary node through the image's own
# cypher-shell over loopback. Uses the password when the state sets one.
args=(-a bolt://127.0.0.1:7687 --format plain)
case "$NEO4J_AUTH" in
  neo4j/*) args+=(-u neo4j -p "${NEO4J_AUTH#neo4j/}") ;;
esac
for _ in $(seq 1 90); do
  if out=$(cypher-shell "${args[@]}" "MERGE (c:Canary {name: 'marker'}) ON CREATE SET c.source = 'seed', c.token = 'vs-canary-4e7a1c9b3f58' RETURN c.token" </dev/null 2>/dev/null); then
    case "$out" in
      *vs-canary-4e7a1c9b3f58*) exit 0 ;;
    esac
  fi
  sleep 2
done
echo "seed did not finish" >&2
exit 1
