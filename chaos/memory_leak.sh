#!/usr/bin/env bash
cd "$(dirname "$0")/.."
dc() { docker compose -f deploy/compose.yml "$@"; }
ID=$(dc ps -q api-blue)
START=$(date +%s)
echo "restarts before: $(docker inspect -f '{{.RestartCount}}' "$ID")"
dc exec -T api-blue touch /tmp/enable_leak
for i in $(seq 15); do
  dc exec -T api-blue python -c "import urllib.request as u; print(u.urlopen(u.Request('http://127.0.0.1:8000/debug/leak', method='POST'), timeout=10).read().decode())" 2>/dev/null || { echo "request $i failed"; break; }
done
sleep 10
echo "restarts after: $(docker inspect -f '{{.RestartCount}}' "$ID")"
docker events --since "$START" --until "$(date +%s)" --filter container="$ID" --filter event=oom --filter event=die \
  --format '{{.Action}} exit={{.Actor.Attributes.exitCode}}'
dc exec -T api-blue rm -f /tmp/enable_leak
