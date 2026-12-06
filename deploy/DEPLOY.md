# Deploying Odoo 20 (Community + Enterprise) with Docker

Branch `20.0-Deploy`. One image, one Postgres (PG 18 + pgvector), optional Caddy for HTTPS.

## What you need
- Docker + Docker Compose v2.17+
- The Odoo source tarball extracted somewhere, e.g. `odoo-20.0+e.20261118/` (contains `odoo/`, `requirements.txt`, `setup.py`).
  It is proprietary: it is **not** in git. Set its path as `ODOO_SRC` in `deploy/.env`.

## Local
```bash
cd deploy
cp .env.example .env              # set POSTGRES_PASSWORD and ODOO_SRC
cp odoo.conf.example odoo.conf    # set admin_passwd (master password)
docker compose up -d --build      # http://localhost:8069

# Restore the dev backup (creates DB "odoo", copies filestore, neutralizes mail/crons):
docker compose up -d db
scripts/restore-backup.sh ../database-backups/odoo_2026-11-18_22-45-54.zip odoo
docker compose up -d odoo
```
Log in with the original admin account of the backup. Demo users use their login as password.

Useful: `docker compose logs -f odoo`, `docker compose exec odoo python -m odoo shell -c /etc/odoo/odoo.conf -d odoo`,
update a module: `docker compose run --rm odoo python -m odoo -c /etc/odoo/odoo.conf -d odoo -u trace_base --stop-after-init`.

## Azure VM (production)
1. VM: Ubuntu 24.04, 2 vCPU / 8 GB (D2s_v5 or similar), 64 GB+ premium SSD. NSG: allow 22 (your IP only), 80, 443. Do **not** open 8069/5432.
2. DNS: A record `odoodemo.emtek.lk` -> VM public IP.
3. Install Docker (`curl -fsSL https://get.docker.com | sh`), add your user to the `docker` group.
4. Copy the repo (git clone this branch) and upload + extract the Odoo tarball to e.g. `/opt/odoo-src`
   (`scp` / `rsync`, then `tar xzf`).
5. In `deploy/`:
   ```bash
   cp .env.example .env            # strong POSTGRES_PASSWORD, ODOO_SRC=/opt/odoo-src, ODOO_CONF=odoo.prod.conf, DOMAIN=odoodemo.emtek.lk
   cp odoo.prod.conf.example odoo.prod.conf   # strong admin_passwd
   docker compose --profile prod up -d --build
   ```
6. Create the production DB named `odoo` at `https://<domain>/web/database/manager` (once; `list_db=False` afterwards
   hides the manager) **without demo data**, or restore a clean backup. Install only the real modules
   (`medical_*`, `trace_*`, `lms_institute` - never the `*_demo*` ones).
7. Enterprise: register the database with your subscription code (Settings > Activate).

### Production checklist
- **Do not restore the dev backup in production**: demo data, logins equal to passwords, and real secrets/hashes inside.
- Backups: nightly `pg_dump` + filestore (or Odoo backup zip) to Azure Blob; test a restore.
- Updates: new source tarball -> change `ODOO_SRC` -> `docker compose up -d --build` -> `-u all --stop-after-init`.
- Keep ports 8069/8072 bound to localhost (`ODOO_BIND=127.0.0.1`); Caddy is the only public entry (80/443).
- Medical module holds patient data: check regulatory/encryption requirements (disk encryption, TLS, access logs).

## Files
| File | Purpose |
|---|---|
| `Dockerfile` | Python 3.12, PG18 client, wkhtmltopdf, rtlcss, Odoo requirements (source mounted, not baked) |
| `docker-compose.yml` | `db` (pgvector/pg18), `odoo`, `caddy` (profile `prod`) |
| `odoo.conf.example` / `odoo.prod.conf.example` | Local vs production Odoo config |
| `Caddyfile` | HTTPS reverse proxy incl. `/websocket` -> 8072 |
| `scripts/restore-backup.sh` | Restore a backup zip from the CLI |
