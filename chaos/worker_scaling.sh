#!/usr/bin/env bash
cd "$(dirname "$0")/.."
dc() { docker compose -f deploy/compose.yml "$@"; }
depth() { dc exec -T rabbitmq rabbitmqctl list_queues -q name messages | awk '$1=="orders"{print $2}'; }
for n in 1 3; do
  dc stop worker >/dev/null 2>&1
  dc exec -T api-blue python -c "import mq; c,ch=mq.connect(); [ch.basic_publish('', 'orders', '1') for _ in range(500)]; c.close()"
  sleep 3
  START=$(date +%s)
  dc up -d --no-recreate --scale worker=$n worker >/dev/null 2>&1
  while [ "$(depth)" != 0 ]; do sleep 2; done
  echo "workers=$n drained 500 messages in $(( $(date +%s) - START ))s"
done
dc up -d --no-recreate --scale worker=1 worker >/dev/null 2>&1
