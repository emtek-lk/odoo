#!/usr/bin/env bash
# Runs ON THE VM (called by the GitHub Action). Pulls the new image, updates installed custom modules, restarts.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ODOO_IMAGE:?ODOO_IMAGE not set}"
[ -f .env ] && [ -f odoo.prod.conf ] || { echo "Missing .env / odoo.prod.conf - run vm-bootstrap.sh first"; exit 1; }
[ -f /opt/odoo-src/odoo/release.py ] || { echo "Odoo source missing in /opt/odoo-src - upload it first (scripts/upload-odoo-src.sh)"; exit 1; }

# remember which image to use for restarts / manual `docker compose` commands
grep -v '^ODOO_IMAGE=' .env > .env.tmp || true
echo "ODOO_IMAGE=$ODOO_IMAGE" >> .env.tmp && mv .env.tmp .env
set -a; . ./.env; set +a
DC="docker compose -f docker-compose.yml"
DB="${ODOO_DB:-odoo}"

echo ">> Pulling $ODOO_IMAGE"
$DC pull odoo
$DC up -d db
until $DC exec -T db pg_isready -U "$POSTGRES_USER" -d postgres >/dev/null 2>&1; do sleep 2; done

if $DC exec -T db psql -U "$POSTGRES_USER" -d postgres -tAc "select 1 from pg_database where datname='$DB'" | grep -q 1; then
  MODS=$($DC run --rm --no-deps -T odoo ls /opt/custom-addons | tr -d '\r' | grep -v '^$' | paste -sd, -)
  INSTALLED=$($DC exec -T db psql -U "$POSTGRES_USER" -d "$DB" -tAc \
    "select string_agg(name, ',') from ir_module_module where state='installed' and name = any(string_to_array('$MODS', ','))" | tr -d '\r')
  $DC exec -T db psql -U "$POSTGRES_USER" -d "$DB" -qc "insert into ir_config_parameter (key, value) values ('web.max_file_upload_size', '536870912') on conflict (key) do nothing" || true
  if [ -n "$INSTALLED" ]; then
    echo ">> Updating installed custom modules: $INSTALLED"
    $DC run --rm --no-deps -T odoo python -m odoo -c /etc/odoo/odoo.conf -d "$DB" -u "$INSTALLED" --stop-after-init --no-http
  fi
else
  echo ">> Database '$DB' not found yet - skipping module update (create or restore it, see DEPLOY.md)"
fi

echo ">> Restarting stack"
$DC up -d --remove-orphans
for i in $(seq 1 40); do
  s=$(docker inspect -f '{{.State.Health.Status}}' odoo20-odoo-1 2>/dev/null || echo starting)
  [ "$s" = healthy ] && { echo ">> Odoo healthy"; docker image prune -f >/dev/null; exit 0; }
  sleep 5
done
echo "!! Odoo did not become healthy"; $DC logs --tail 60 odoo; exit 1
