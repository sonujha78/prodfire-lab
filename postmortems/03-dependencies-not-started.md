# Postmortem 03: new release unhealthy during first deploy test

- **Impact:** all three deploy tests failed the health check.
- **Trigger:** a DNS failure stopped the Traefik image pull, so the stack never started.
- **Cause:** `deploy.sh` used `--no-deps`, so the API started without PostgreSQL and RabbitMQ.
- **Fix:** removed `--no-deps`; reran all three tests with the expected results.
