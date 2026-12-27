# Runbook: queue backlog

**Alert:** `QueueBacklog` (more than 50 ready messages for 1 minute)

1. Check the worker: `docker compose -f deploy/compose.yml ps -a worker`
2. Read its logs: `docker compose -f deploy/compose.yml logs --tail=100 worker`
3. Restart it: `docker compose -f deploy/compose.yml start worker`
4. Watch the queue depth fall in Grafana, and check `orders.dead` for failed messages.
