# Postmortem 02: table lock exhausted the pool (lab exercise)

- **Impact:** order inserts were blocked while the lock was held.
- **Cause:** a transaction held `ACCESS EXCLUSIVE` on `orders` during `pg_sleep`.
- **Detection:** `HighErrorRate` fired on the second run (only pending on the first).
- **Diagnosis:** `pg_blocking_pids()` showed 10 inserts blocked by one session.
- **Recovery:** `pg_terminate_backend` returned `t`; the next order returned `201`.
- **Prevention added later:** `lock_timeout` 3 s and `statement_timeout` 5 s through PgBouncer.
