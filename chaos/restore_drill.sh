#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dc() { docker compose -f deploy/compose.yml "$@"; }
sql() { dc exec -T postgres psql -v ON_ERROR_STOP=1 -U app -d orders -tAc "$1"; }

dc exec -T postgres pg_dump -U app orders > backups/pre-drill.sql
dc exec -T -u postgres postgres pgbackrest --stanza=main --type=full backup
sleep 2

sql "INSERT INTO orders (item, quantity) VALUES ('after-backup', 1)"
BEFORE=$(sql "SELECT count(*) FROM orders")
TARGET=$(sql "SELECT now()")
sleep 2
sql "DROP TABLE orders"
sql "SELECT pg_switch_wal()"
sleep 5
echo "DELETED. rows before: $BEFORE, restore target: $TARGET"

START=$(date +%s)
dc stop api-blue api-green worker postgres
dc run --rm --no-deps -T --user postgres postgres pgbackrest --stanza=main --delta \
  --type=time "--target=$TARGET" --target-action=promote restore
dc up -d --wait postgres
until [ "$(sql 'SELECT pg_is_in_recovery()')" = f ]; do sleep 1; done
dc up -d --wait api-blue api-green worker
echo "RESTORED. rows: $(sql 'SELECT count(*) FROM orders') (expected $BEFORE), took $(( $(date +%s) - START ))s"
