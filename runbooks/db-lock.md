# Runbook: database lock and pool exhaustion

**Alert:** `HighErrorRate`

1. Find waiting and blocking sessions:
   ```sql
   SELECT pid, pg_blocking_pids(pid) AS blocked_by, state, wait_event_type,
          now() - query_start AS age, left(query, 60)
   FROM pg_stat_activity WHERE datname = 'orders';
   ```
2. Confirm the blocking session is safe to stop.
3. Stop it: `SELECT pg_terminate_backend(<pid>);`
4. Verify that new orders return 201 and the error rate falls.
