#!/usr/bin/env bash
cd "$(dirname "$0")/.."
docker compose -f deploy/compose.yml exec -T postgres psql -U app -d orders \
  -c "BEGIN; LOCK TABLE orders IN ACCESS EXCLUSIVE MODE; SELECT pg_sleep(120); COMMIT;" &
sleep 2
for s in $(seq 90); do
  for i in $(seq 10); do
    curl -s -o /dev/null --max-time 10 -X POST localhost:8000/orders \
      -H 'Content-Type: application/json' -d '{"item":"chaos","quantity":1}' &
  done
  sleep 1
done
wait
