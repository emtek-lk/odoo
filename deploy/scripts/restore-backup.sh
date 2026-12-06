#!/usr/bin/env bash
# Restore an Odoo backup zip (dump.sql + filestore/) into the running compose stack.
# Usage: scripts/restore-backup.sh <backup.zip> [db_name] [--no-neutralize]
# Run from anywhere; the db service must be up (docker compose up -d db).
set -euo pipefail
cd "$(dirname "$0")/.."
ZIP="${1:?usage: restore-backup.sh <backup.zip> [db_name] [--no-neutralize]}"
DB="${2:-odoo}"
NEUTRALIZE=1; [ "${3:-}" = "--no-neutralize" ] && NEUTRALIZE=0
set -a; . ./.env; set +a
ZIP="$(cd "$(dirname "$ZIP")" && pwd)/$(basename "$ZIP")"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
echo ">> Extracting $ZIP"
unzip -q "$ZIP" -d "$TMP"
[ -f "$TMP/dump.sql" ] || { echo "dump.sql not found in zip"; exit 1; }

PSQL=(docker compose exec -T db psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER")
echo ">> Creating database \"$DB\" (fails if it already exists)"
"${PSQL[@]}" -d postgres -c "CREATE DATABASE \"$DB\" TEMPLATE template0 ENCODING 'UTF8'"
echo ">> Loading dump.sql (this takes a minute)"
"${PSQL[@]}" -q -d "$DB" < "$TMP/dump.sql" >/dev/null

if [ -d "$TMP/filestore" ]; then
  echo ">> Copying filestore into the odoo-data volume"
  docker compose run --rm --no-deps -T -v "$TMP/filestore:/restore:ro" --entrypoint sh odoo \
    -c "mkdir -p /var/lib/odoo/filestore/$DB && cp -a /restore/. /var/lib/odoo/filestore/$DB/"
fi

if [ "$NEUTRALIZE" = 1 ]; then
  echo ">> Neutralizing DB (disables outgoing mail, crons, payment providers...)"
  docker compose run --rm --no-deps -T odoo python -m odoo neutralize -c /etc/odoo/odoo.conf -d "$DB"
fi
echo ">> Done. Open http://localhost:8069 and log in with the ORIGINAL admin account."
