# ProdFire Lab

A small order-processing platform that I deploy, monitor, break and repair on one Ubuntu laptop, without Kubernetes. It is a personal learning lab, not a production system.

## Why
Bad releases, stuck workers and database locks are everyday production problems. This lab lets me cause them safely and practise detection, diagnosis, recovery and prevention.

## Architecture
```mermaid
flowchart LR
  C[Client] --> T[Traefik]
  T -->|live color| B[API blue]
  T -.->|idle color| G[API green]
  B --> P[(PostgreSQL)]
  B --> R[(Redis)]
  B --> Q[[RabbitMQ]]
  Q --> W[Worker]
  W --> P
```
```mermaid
flowchart LR
  API[API blue and green] --> PR[Prometheus]
  MQ[RabbitMQ] --> PR
  PR --> AM[Alertmanager]
  PR --> GF[Grafana]
```
Both colors use the same database, so schema changes must stay backward compatible.

## Delivery
```mermaid
flowchart LR
  Push[git push] --> Sec[Gitleaks] --> Test[pytest] --> Build[Docker build] --> Scan[Trivy] --> Reg[GHCR]
```
```mermaid
flowchart TD
  D[deploy.sh image] --> S[Start idle color]
  S --> H{Healthy?}
  H -->|no| X[Stop it, keep old color]
  H -->|yes| W[Switch Traefik]
  W --> K{10 test orders pass?}
  K -->|no| RB[Roll back]
  K -->|yes| OK[New color live]
```
Deployment is run by hand on the laptop.

## Stack
FastAPI, PostgreSQL, Redis, RabbitMQ, Docker Compose, Traefik, GitHub Actions, GHCR, Gitleaks, Trivy (fails on fixable CRITICAL findings), Prometheus, Alertmanager, Grafana.

## Run it
Needs Docker with Compose.
```bash
git clone https://github.com/sonujha78/prodfire-lab.git && cd prodfire-lab
cp deploy/.env.example deploy/.env      # fill in all three passwords
docker compose -f deploy/compose.yml up -d --build --wait
./deploy/deploy.sh prodfire-app:local
```
API: `localhost:8000`, Prometheus: `localhost:9090`, Grafana: `localhost:3000` (user `admin`).

## Incidents
### 1. Bad release and rollback
Test with `BROKEN=true` or `FAIL_ORDERS=true` before the deploy command. Observed results:
```text
FAILED health check. Traffic stays on blue.
Smoke test got 500. ROLLED BACK to blue.
```
[Runbook](runbooks/bad-release.md)

### 2. Queue backlog
Stop the worker and send 100 orders.

![QueueBacklog alert firing](docs/screenshots/queue-backlog-firing.png)
![Grafana queue depth at 100](docs/screenshots/grafana-queue-backlog.png)

[Runbook](runbooks/queue-backlog.md) · [Postmortem](postmortems/01-queue-backlog.md)

### 3. Database lock and pool exhaustion
Run `./chaos/db_pool.sh`.

![Sessions waiting on a lock](docs/screenshots/db-lock-diagnosis.png)
![HighErrorRate alert pending](docs/screenshots/high-error-rate-pending.png)

[Runbook](runbooks/db-lock.md) · [Postmortem](postmortems/02-db-lock.md)

### Found while building
[Dependencies not started during deploy](postmortems/03-dependencies-not-started.md)

## Known limits
- Alertmanager has no notification channel yet.
- If publishing to the queue fails, the order stays pending.
- A stopped color shows as a down target in Prometheus.

## Roadmap (not built yet)
Terraform, Ansible, Loki and Tempo, backups with restore drills, and more incident scenarios.

## License
MIT
