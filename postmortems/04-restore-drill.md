# Postmortem 04: first restore drill failed (lab exercise, 27 December 2026)

- **Impact:** `orders` table stayed deleted and the app was stopped until manual recovery.
- **Cause:** the restore target was less than one second after the backup stop time, so pgBackRest found no earlier backup set (error 075).
- **Recovery:** restored with an explicit `--set`; 127 of 127 rows returned.
- **Fix:** the drill now waits 2 seconds after the backup. Rerun: 128 of 128 rows in 14 seconds.
- **Limit:** the backup repository is on the same disk as the database.
