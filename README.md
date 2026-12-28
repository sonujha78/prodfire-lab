# ProdFire Lab

A small order-processing platform that I deploy, observe, break and repair on one Ubuntu laptop, without Kubernetes.

This is a **personal learning lab**, not a production system. All numbers below come from my own test runs.

## Contents
1. [Why I built it](#1-why-i-built-it)
2. [Architecture](#2-architecture)
3. [Stack and reasons](#3-stack-and-reasons)
4. [Run it](#4-run-it)
5. [How I built it, step by step](#5-how-i-built-it-step-by-step)
6. [Incident drills](#6-incident-drills)
7. [Alerts and SLOs](#7-alerts-and-slos)
8. [Problems I hit while building](#8-problems-i-hit-while-building)
9. [Known limits](#9-known-limits)
10. [What I learned](#10-what-i-learned)

## 1. Why I built it
Tutorials usually stop when the app starts. Day-to-day operations work begins after that: a release breaks, a lock stops writes, a disk fills, memory runs out, or someone drops a table. I wanted to cause these failures safely and practise four things for each: **detect, diagnose, recover, prevent**.

Kubernetes is left out on purpose, so the whole lab fits on a laptop.

## 2. Architecture

### Request path
```mermaid
flowchart LR
  C[Client or k6] -->|HTTP 8000, HTTPS 8443| T[Traefik]
  T --> B[API blue]
  T --> G[API green]
  B --> PB[PgBouncer]
  G --> PB
  PB --> P[(PostgreSQL)]
  B --> R[(Redis)]
  G --> R
  B --> Q[[RabbitMQ orders]]
  G --> Q
  Q --> W[Worker]
  W --> PB
  Q -.failed message.-> D[[orders.dead]]
  P -->|WAL and backups| BK[(pgBackRest repo)]
```

`POST /orders` inserts a row with status `pending` and publishes its id to RabbitMQ. The worker marks it `done`. `GET /orders/{id}` reads Redis first and falls back to PostgreSQL.

### Observability path
```mermaid
flowchart LR
  APP[API blue and green] -->|metrics| PR[Prometheus]
  RMQ[RabbitMQ] --> PR
  NE[node_exporter] --> PR
  CA[cAdvisor] --> PR
  BB[Blackbox TLS probe] --> PR
  PR --> AM[Alertmanager] --> WH[Local webhook receiver]
  DL[Container logs] --> AL[Grafana Alloy] --> LK[Loki]
  APP -->|OTLP traces| TE[Tempo]
  W[Worker] -->|OTLP traces| TE
  PR --> GF[Grafana]
  LK --> GF
  TE --> GF
```

### Delivery path
```mermaid
flowchart LR
  DEV[git commit] -->|pre-commit Gitleaks| PUSH[git push]
  PUSH --> S[Secret scan] --> U[Unit tests] --> BU[Docker build] --> TR[Trivy scan] --> REG[GHCR]
```
CI runs on GitHub-hosted runners. Deployment is run by hand on the laptop with a locally built image; pulling the GHCR image into the deploy scripts has not been tested.

![CI runs](docs/screenshots/ci-runs.png)

## 3. Stack and reasons

| Tool | Job | Why |
| --- | --- | --- |
| FastAPI, Python 3.12 | Orders API and worker | Small app, so the focus stays on operations |
| PostgreSQL 16, PgBouncer | Data and connection pooling | Reuses database connections |
| Redis, RabbitMQ | Cache and job queue | Common dependencies that can fail |
| Docker Compose | Run everything | Light enough for a laptop |
| Traefik | Routing, blue-green, canary, rate limit, TLS | Reloads routing files without restart |
| Terraform (Docker provider) | node_exporter container | Plan, apply and drift practice |
| Ansible | Host tools, Docker service, cron | Repeatable and idempotent |
| GitHub Actions, GHCR | CI and image registry | Widely used |
| Gitleaks, Trivy, SOPS with age | Secrets and image security | Stop leaks early |
| Prometheus, Alertmanager, Grafana | Metrics and alerts | Standard monitoring set |
| cAdvisor, node_exporter, Blackbox | Container, host and TLS metrics | Cover what the app cannot report |
| Loki, Alloy | Logs | One place to search |
| Tempo, OpenTelemetry | Traces | Follow one order across services |
| pgBackRest | Backup and point-in-time restore | Recover from deleted data |
| k6 | Load test | Check behaviour under traffic |

## 4. Run it

Needs Docker with Compose, OpenSSL and about 16 GB RAM for the full stack (that is what I used). These steps have **not yet been verified from a clean clone**.

```bash
git clone https://github.com/sonujha78/prodfire-lab.git && cd prodfire-lab
git config core.hooksPath .githooks
cp deploy/.env.example deploy/.env        # fill in all three passwords
./deploy/renew_cert.sh 90                 # local TLS certificate
make up
docker compose -f deploy/compose.yml exec -u postgres postgres pgbackrest --stanza=main stanza-create
./deploy/deploy.sh prodfire-app:local     # creates the Traefik route
docker compose -f deploy/compose.yml exec -T postgres psql -U app -d orders < migrations/001_index_orders_item.sql
curl -X POST localhost:8000/orders -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}'
```

| Service | Address |
| --- | --- |
| API | `localhost:8000`, `localhost:8443` |
| Grafana (user `admin`) | `localhost:3000` |
| Prometheus | `localhost:9090` |
| Alertmanager | `localhost:9093` |

`deploy/secrets.enc.env` is encrypted with my own age key, so you need your own `.env`.

Make targets: `up`, `down`, `ps`, `test`, `deploy`, `canary`, `restore-drill`.

## 5. How I built it, step by step

### Step 1: Repository and secret hook
**Why:** a leaked secret is hardest to fix after it is pushed. So the guard came before the code.
**How:** MIT license, `.gitignore` for `.env`, keys and state files, and a `.githooks/pre-commit` that runs Gitleaks on staged changes.

### Step 2: API, worker and tests
**Why:** I needed a system with a database, cache and queue, because most incidents live between services.
**How:** `app/main.py`, `app/worker.py`, `app/mq.py`. `/health` says the process is alive. `/ready` also checks the database. Short Redis timeouts allow a database fallback. Failed messages go to `orders.dead`. Three unit tests run without any external service.

### Step 3: Containers
**Why:** the same image should run locally and in CI.
**How:** a slim Python image running as a non-root user, health checks, memory limits, named volumes and admin ports bound to `127.0.0.1`.

### Step 4: CI
**Why:** no image should be pushed without passing checks.
**How:** `.github/workflows/ci.yml` does secret scan, tests, build, Trivy scan (fails on fixable CRITICAL findings) and push to GHCR. Actions are pinned to a commit SHA. Trivy is pinned to 0.69.3 because some 0.69.x releases were compromised in 2026.

### Step 5: Blue-green deploy with rollback
**Why:** to release without sending users to a broken version.
```mermaid
flowchart TD
  A[deploy.sh image] --> B[Start idle color]
  B --> C{Healthy?}
  C -->|no| D[Stop it, old color stays]
  C -->|yes| E[Switch Traefik]
  E --> F{10 test orders pass?}
  F -->|no| G[Switch back]
  F -->|yes| H[New color live]
```
**Result:** all three paths seen: `SUCCESS`, `FAILED health check`, `Smoke test got 500. ROLLED BACK`.

### Step 6: Canary release
**Why:** blue-green moves all traffic at once. Canary limits who is affected.
**How:** `deploy/canary.sh` sends 10% to the new color, makes 100 orders and then promotes or aborts. Worker containers are not part of blue-green or canary.
**Result:** good release `0 of 100` failed and was promoted. Bad release `10 of 100` failed and was aborted.

### Step 7: Rate limit
**Why:** protect the backend from a flood.
**How:** Traefik middleware on the HTTP entrypoint, 100 requests per second with burst 100.
**Result:** of 1000 fast requests to `/health`, 238 got `200` and 762 got `429`.

### Step 8: Terraform
**Why:** to practise infrastructure state and drift.
**How:** `terraform/main.tf` manages the node_exporter container on the Compose network, so start the stack first. Run `terraform init` and `terraform apply` in that folder, with Terraform 1.9.8.
**Result:** I removed the container by hand; `plan` showed `1 to add` and `apply` restored it.

### Step 9: Ansible
**Why:** host setup should not depend on memory.
**How:** `ansible-playbook ansible/host.yml -K` installs tools, keeps Docker enabled, creates `daemon.json` only if missing and adds a daily certificate check.
**Result:** a repeat run reported `changed=0`.

### Step 10: Metrics and dashboard
**Why:** you cannot fix what you cannot see.
**How:** the API exposes request count and latency; RabbitMQ exposes queue depth. Prometheus scrapes them and Grafana is provisioned from files.

![Prometheus targets](docs/screenshots/prometheus-targets.png)

### Step 11: Logs
**Why:** metrics say that something is wrong; logs help say why.
**How:** Alloy reads container logs through the Docker socket and sends them to Loki.
Query: `{service=~"api-blue|api-green"} |= "POST /orders"`

![Loki logs](docs/screenshots/loki-logs.png)

### Step 12: Traces
**Why:** to see where time goes across API, database, queue and worker.
**How:** `opentelemetry-instrument` wraps the API and worker and exports OTLP over HTTP to Tempo. TraceQL: `{ name = "POST /orders" }`
**Result:** one trace with 8 spans, from `INSERT` through the queue to the worker's `UPDATE`.

![Trace across API and worker](docs/screenshots/tempo-trace.png)

### Step 13: Backup and restore
**Why:** a backup is only useful if a restore works.
**How:** PostgreSQL archives WAL with pgBackRest. `chaos/restore_drill.sh` takes a full backup, adds a row, drops the table and restores to just before the drop.
**Result:** 128 of 128 rows back in 14 seconds on a database of about 30 MB.

### Step 14: Performance
**Why:** a missing index is a common cause of slow APIs.
**How:** seeded 500,000 rows and compared `EXPLAIN ANALYZE` before and after `CREATE INDEX CONCURRENTLY`.
**Result:** `Parallel Seq Scan` 20.7 ms became `Index Scan` 0.095 ms.

### Step 15: Connection pooling and timeouts
**Why:** the worker opens a connection for every message, and a lock should not hold requests for long.
**How:** PgBouncer in transaction mode, `lock_timeout` 3 s and `statement_timeout` 5 s set on its server connections.
**Result:** 50 of 50 orders succeeded through the pool; both timeouts confirmed with `SHOW`.

### Step 16: Secrets
**Why:** secrets need to be stored safely, not in plain text in Git.
**How:** SOPS with an age key kept outside the repository; `deploy/secrets.enc.env` is committed. Decrypted output matched the original. The deploy scripts still read the local `.env`.

### Step 17: Alerting
**How:** Alertmanager sends alerts to a small local receiver (`observability/webhook.py`), standing in for Slack or PagerDuty.
**Result:** `NOTIFY FIRING ApiDown`, then `NOTIFY RESOLVED ApiDown`.

## 6. Incident drills

### 6.1 Bad release
- **Cause it:** `BROKEN=true` or `FAIL_ORDERS=true` before `deploy.sh`.
- **Result:** blocked by the health check, or rolled back by the smoke test.
- **Runbook:** [bad-release](runbooks/bad-release.md)

### 6.2 Database lock and pool exhaustion
- **Cause it:** `./chaos/db_pool.sh`
- **Detect:** `HighErrorRate`.
- **Diagnose:** `pg_blocking_pids()` showed one `LOCK TABLE` session blocking 10 inserts.
- **Recover:** `pg_terminate_backend(<pid>)`, then a new order returned `201`.

![HighErrorRate](docs/screenshots/high-error-rate-firing.png)
![Blocker found and terminated](docs/screenshots/db-lock-recovery.png)

This drill was captured before the database timeouts of step 15 were added. [Runbook](runbooks/db-lock.md), [postmortem](postmortems/02-db-lock.md)

### 6.3 Memory leak and OOM kill
- **Cause it:** `./chaos/memory_leak.sh` (the leak endpoint needs a flag file in the container).
- **Result:** the 9th 50 MB chunk failed, `exit=137`, and Docker restarted the container. Swap explains why it went beyond the 256 MB limit.
- **Detect:** `ApiRestarted`, and `ContainerMemoryHigh` above 80% of the limit.

![ApiRestarted](docs/screenshots/api-restarted-firing.png)
![ContainerMemoryHigh](docs/screenshots/container-memory-firing.png)

### 6.4 Disk full
- **Setup:** `sudo mount -t tmpfs -o size=100m,mode=1777 tmpfs /mnt/prodfire-disk`, then restart node_exporter. The mount is lost after a reboot.
- **Cause it:** `./chaos/disk_full.sh`
- **Detect:** `DiskAlmostFull`; `DiskWillFillSoon` fired during a slow-fill test.
- **Recover:** find the file with `du`, then `truncate`. Deleting an open log file does not free space at once.

### 6.5 Certificate expiry
- **Cause it:** `./deploy/renew_cert.sh 5`
- **Detect:** `CertExpiringSoon` from the Blackbox probe.
- **Recover:** `./deploy/renew_cert.sh 90`; Traefik reloads it without restart.
- **Prevent:** `deploy/auto_renew.sh` runs daily from cron and renews under 14 days.

![Disk and certificate alerts](docs/screenshots/disk-and-cert-firing.png)

### 6.6 Queue backlog and worker scaling
- **Cause it:** stop the worker and send 100 orders.

![QueueBacklog](docs/screenshots/queue-backlog-firing.png)
![Queue depth](docs/screenshots/grafana-queue-backlog.png)

- **Scaling:** `./chaos/worker_scaling.sh` drained 500 messages in 66 s with 1 worker and 28 s with 3.
- **Dead letters:** a bad message landed in `orders.dead`. A `DeadLetters` alert is defined, but I did not capture it firing.

### 6.7 Redis outage
- **Cause it:** k6 with `load/redis_outage.js` while Redis is stopped for 20 s.
```bash
docker run --rm -i --network prodfire_default grafana/k6:0.55.0 run - < load/redis_outage.js
```
- **Result:** 2779 requests, 0 failed, p95 37.8 ms, at about 46 requests per second (run before the rate limit and tracing were final).

### 6.8 Deleted data
`./chaos/restore_drill.sh`, see step 13 and [postmortem](postmortems/04-restore-drill.md).

### 6.9 Committed secret
`./chaos/secret_leak.sh` creates a throwaway private key and tries to commit it. Gitleaks found 1 leak and blocked the commit. With a real leak, rotate the secret first; removing the file is not enough.

### 6.10 Slow query
See step 14.

### 6.11 Infrastructure drift
See step 8.

## 7. Alerts and SLOs

**Targets:** 99.5% successful requests over 30 days, p95 under 300 ms, at most 5 minutes of data lost, database restored within 30 minutes. The 30-day target has not been measured, and there is no latency alert yet.

| Alert | Meaning |
| --- | --- |
| ErrorBudgetBurn | Budget burning over 14.4 times too fast (1 h and 5 m) |
| HighErrorRate | Over 5% of requests fail |
| ApiDown | Both API colors down |
| ApiRestarted | API process restarted (also after deploys) |
| ContainerMemoryHigh | API above 80% of memory limit |
| QueueBacklog | Over 50 messages waiting |
| DeadLetters | Messages in the dead-letter queue |
| DiskAlmostFull | Test disk below 15% free |
| DiskWillFillSoon | Test disk predicted full within 1 hour |
| CertExpiringSoon | Certificate expires within 14 days |

![Error budget burn](docs/screenshots/error-budget-burn.png)

## 8. Problems I hit while building

| Problem | Cause | Fix |
| --- | --- | --- |
| New release always unhealthy | `--no-deps` left dependencies down, after a DNS failure | Removed the flag ([postmortem](postmortems/03-dependencies-not-started.md)) |
| Containers healthy but no traces | Exporter defaulted to gRPC and settings never reached the containers | Set them in the Dockerfile ([postmortem](postmortems/05-silent-tracing.md)) |
| Restore found no backup | Target was under 1 s after backup end | Wait 2 s ([postmortem](postmortems/04-restore-drill.md)) |
| PgBouncer would not start | Image had no `pgbouncer` user | Run as `nobody` |
| cAdvisor crashed | 0.56.1 panicked on Docker 29.1.3 | Upgraded to v0.61.1 ([postmortem](postmortems/06-cadvisor-crash.md)) |
| Deploy could target the live color | Canary changed the routing file format | Fixed color detection |
| Alerts not captured | I fixed the fault before the alert window passed | Wait for `FIRING`, then recover |

## 9. Known limits
- One machine, so there is no real high availability.
- Backups are on the same disk as the database.
- Alloy reads the Docker socket and cAdvisor runs privileged; both have wide host access.
- If publishing to RabbitMQ fails, the order stays `pending`.
- A stopped color shows as a down target in Prometheus.
- Deploy scripts and CI are not connected; deployment is manual.
- Images are pinned by version tag, not by digest.

## 10. What I learned
- A green health check does not prove that everything works. Check logs and telemetry too.
- Alert on what users feel, and test that each alert really fires.
- A backup is not trusted until a restore has been practised.
- Small blast radius matters: canary kept a bad release to 10% of traffic.
- Write down failures. Most of my learning came from section 8.

## License
MIT
