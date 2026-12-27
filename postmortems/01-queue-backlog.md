# Postmortem 01: queue backlog (lab exercise, 27 December 2026)

- **Impact:** 100 orders stayed pending.
- **Cause:** the worker was stopped on purpose.
- **Detection:** `QueueBacklog` fired; Grafana showed queue depth at 100.
- **Recovery:** start the worker.
- **Follow-up:** send alerts to a real channel; add a worker-down alert.
