#!/usr/bin/env bash
# One-time (and per Odoo upgrade) upload of the proprietary Odoo source to the VM.
# Usage: scripts/upload-odoo-src.sh <path-to-extracted-odoo-20.0+e-folder> <vm-ip-or-host> [ssh-key]
set -euo pipefail
SRC="${1:?path to extracted odoo source}"; HOST="${2:?vm host}"; KEY="${3:-$HOME/.ssh/odoodemo_deploy}"
[ -f "$SRC/odoo/release.py" ] || { echo "$SRC does not look like an Odoo source tree"; exit 1; }
rsync -az --info=progress2 --delete -e "ssh -i $KEY -o IdentitiesOnly=yes" "$SRC"/ "ashan@$HOST:/opt/odoo-src/"
