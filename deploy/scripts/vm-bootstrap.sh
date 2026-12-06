#!/usr/bin/env bash
# One-time VM setup. Runs as root (via `az vm run-command`). Args: <admin-user> <domain>
set -euo pipefail
USER_NAME="${1:?admin user}"; DOMAIN="${2:?domain}"
HOME_DIR="/home/$USER_NAME"
export DEBIAN_FRONTEND=noninteractive

# 4 GB swap (VM has 1 GB RAM)
if [ ! -f /swapfile ]; then
  fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
  echo 'vm.swappiness=30' > /etc/sysctl.d/99-swap.conf && sysctl -p /etc/sysctl.d/99-swap.conf
fi

apt-get update -y
apt-get install -y fail2ban ca-certificates curl rsync unzip
command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh
usermod -aG docker "$USER_NAME"
systemctl enable --now fail2ban docker

install -d -o "$USER_NAME" -g "$USER_NAME" /opt/odoo-src "$HOME_DIR/odoo-deploy" "$HOME_DIR/odoo-deploy/scripts"
cd "$HOME_DIR/odoo-deploy"
if [ ! -f .env ]; then
  PGPASS=$(openssl rand -hex 16); MASTER=$(openssl rand -hex 16)
  cat > .env <<ENV
POSTGRES_USER=odoo
POSTGRES_PASSWORD=$PGPASS
ODOO_SRC=/opt/odoo-src
ODOO_CONF=odoo.prod.conf
ODOO_BIND=127.0.0.1
DOMAIN=$DOMAIN
COMPOSE_PROFILES=prod
WS_UPSTREAM=odoo:8069
ENV
  cat > odoo.prod.conf <<CONF
[options]
admin_passwd = $MASTER
addons_path = /opt/odoo-src/odoo/addons,/opt/custom-addons
data_dir = /var/lib/odoo
http_interface = 0.0.0.0
http_port = 8069
gevent_port = 8072
proxy_mode = True
# DB manager enabled so the backup can be restored from the UI; set False once the DB exists
list_db = True
dbfilter = ^odoo\$
db_template = template1
db_maxconn = 32
workers = 0
max_cron_threads = 1
dev_mode =
log_level = warn
without_demo = all
limit_time_cpu = 600
limit_time_real = 1200
CONF
  chmod 600 .env odoo.prod.conf
fi
chown -R "$USER_NAME:$USER_NAME" "$HOME_DIR/odoo-deploy"
echo "VM bootstrap done. Secrets live only in $HOME_DIR/odoo-deploy/.env and odoo.prod.conf"
