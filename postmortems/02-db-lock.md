# Postmortem 02: table lock exhausted the API pool (lab exercise, 27 December 2026)

- **Impact:** order inserts were blocked while the lock was held.
- **Cause:** a transaction held `ACCESS EXCLUSIVE` on `orders` during `pg_sleep(120)`.
- **Evidence:** 10 INSERT sessions waiting on `Lock`, matching the pool size of 10.
- **Detection:** `HighErrorRate` was captured in PENDING state.
- **Recovery:** the lock released when the transaction committed. The terminate command was run afterwards and matched 0 sessions, so manual recovery is still untested.
- **Follow-up:** set `lock_timeout` and `statement_timeout`; rehearse the manual termination.
