# Runbook: bad release

**Signal:** `deploy.sh` reports a failed health check or rollback, or `HighErrorRate` fires after a release.

1. Check the live color: `cat deploy/traefik/active.yml`
2. Check logs: `docker compose -f deploy/compose.yml logs --tail=100 api-blue api-green`
3. If the bad version is live, redeploy the last good image: `./deploy/deploy.sh <image>`
4. Verify: `curl -s localhost:8000/health` and create a test order.
