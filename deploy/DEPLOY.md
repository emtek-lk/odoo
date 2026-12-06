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

## Azure VM + CI/CD (odoodemo.emtek.lk)
Naming follows the subscription pattern: `rg-odoodemo`, `odoodemo-vm01`, `odoodemo-vm01-vnet|nsg|ip|nic`, region `eastasia`,
size `Standard_B2ats_v2` (2 vCPU, **1 GiB** RAM, free-eligible), Ubuntu 24.04, 64 GB Premium SSD, user `ashan` (password + SSH key login).

**One-time setup (run by you, nothing is created until you do):**
```bash
export VM_ADMIN_PASSWORD='...'            # never commit it
deploy/scripts/provision-azure.sh         # RG, network, VM, docker+swap+fail2ban, GitHub secrets
# DNS: A record odoodemo.emtek.lk -> printed IP
deploy/scripts/upload-odoo-src.sh ~/Downloads/odoo-20.0+e.20261118 <vm-ip>   # proprietary source, 2.2 GB, never via CI
```
GitHub secrets created: `AZURE_VM_HOST`, `AZURE_VM_USER`, `AZURE_VM_SSH_KEY`, `AZURE_VM_KNOWN_HOSTS`.

**Every push to `20.0-Deploy`** (`.github/workflows/deploy.yml`):
1. builds `deploy/Dockerfile` (python deps + custom-addons baked in), pushes `ghcr.io/emtek-lk/odoo:20.0-deploy` and `:<sha>`;
2. SSHes to the VM, copies compose/Caddy/scripts, logs in to GHCR;
3. `scripts/remote-deploy.sh`: pulls the image, runs `-u` on the *installed* custom modules, restarts, waits for healthy.
Rollback: re-run the workflow on an older commit, or set `ODOO_IMAGE=ghcr.io/emtek-lk/odoo:<old-sha>` on the VM and `docker compose -f docker-compose.yml up -d`.

**First database** (on the VM, in `~/odoo-deploy`): the DB manager is enabled (`list_db=True`): import your backup at `https://odoodemo.emtek.lk/web/database/manager` (master password = `admin_passwd` in `~/odoo-deploy/odoo.prod.conf` on the VM; uploads up to 5 GB via Caddy). Afterwards set `list_db = False`. CLI alternative:
`scripts/restore-backup.sh <backup.zip> odoo` (copy the zip over first) or create it once:
`docker compose -f docker-compose.yml run --rm odoo python -m odoo -c /etc/odoo/odoo.conf -d odoo -i base,<your modules> --without-demo=all --stop-after-init`.
Then enable Enterprise with your subscription code.

### 1 GiB RAM notes
Odoo+Postgres idle at ~460 MB, so the VM runs with a 4 GB swap file, `workers = 0`, 32 DB connections. Expect slow first page loads
and keep to a few users. If it struggles, resize to `Standard_B2as_v2` (8 GB) and set `workers`, `WS_UPSTREAM=odoo:8072`.

### Production checklist
- Do not restore the dev backup as-is on a public site (demo logins = passwords, secrets/hashes inside); at least change all passwords.
- SSH is open to the internet (GitHub runners need it) and password login is on: use a strong password; fail2ban is installed.
- Backups: nightly `pg_dump` + filestore to Azure Blob; test a restore.
- Patient data (medical modules): check regulatory/encryption requirements.

## Files
| File | Purpose |
|---|---|
| `Dockerfile` | Python 3.12, PG18 client, wkhtmltopdf, rtlcss, requirements, custom-addons baked in (Odoo source mounted, not baked) |
| `docker-compose.yml` / `.override.yml` | base stack used on the VM / local-only build + live addons mount |
| `odoo.conf.example` / `odoo.prod.conf.example` | Local vs production Odoo config |
| `Caddyfile` | HTTPS reverse proxy incl. `/websocket` -> 8072 |
| `scripts/restore-backup.sh` | Restore a backup zip from the CLI |
| `scripts/provision-azure.sh`, `vm-bootstrap.sh`, `upload-odoo-src.sh`, `remote-deploy.sh` | Azure/GitHub setup and deploy |
