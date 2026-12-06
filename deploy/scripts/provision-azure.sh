#!/usr/bin/env bash
# Creates the Azure resources + GitHub secrets for the Odoo demo VM. NOT run automatically - run it yourself.
# Needs: az (logged in), gh (admin on the repo), ssh-keygen.   Usage: VM_ADMIN_PASSWORD='...' scripts/provision-azure.sh
# Naming follows the existing subscription pattern (rg-eltu / eltu-vm01 / eltu-vm01-vnet|nsg|ip).
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=odoodemo
LOCATION=eastasia
RG="rg-$PROJECT"
VM="$PROJECT-vm01"
VNET="$VM-vnet"; SUBNET=default; NSG="$VM-nsg"; PIP="$VM-ip"; NIC="$VM-nic"
SIZE=Standard_B2ats_v2
ADMIN=ashan
DOMAIN=odoodemo.emtek.lk
REPO=emtek-lk/odoo
KEY="$HOME/.ssh/${PROJECT}_deploy"
: "${VM_ADMIN_PASSWORD:?set VM_ADMIN_PASSWORD}"

[ -f "$KEY" ] || ssh-keygen -t ed25519 -N "" -C "github-actions-$PROJECT" -f "$KEY"

echo ">> Resource group $RG"
az group create -n "$RG" -l "$LOCATION" -o none
echo ">> Network"
az network vnet create -g "$RG" -n "$VNET" -l "$LOCATION" --address-prefixes 10.2.0.0/16 --subnet-name "$SUBNET" --subnet-prefixes 10.2.1.0/24 -o none
az network nsg create -g "$RG" -n "$NSG" -l "$LOCATION" -o none
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n SSH   --priority 300 --destination-port-ranges 22  --access Allow --protocol Tcp -o none
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n HTTPS --priority 320 --destination-port-ranges 443 --access Allow --protocol Tcp -o none
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n HTTP  --priority 340 --destination-port-ranges 80  --access Allow --protocol Tcp -o none
az network public-ip create -g "$RG" -n "$PIP" -l "$LOCATION" --sku Standard --allocation-method Static -o none
az network nic create -g "$RG" -n "$NIC" -l "$LOCATION" --vnet-name "$VNET" --subnet "$SUBNET" --network-security-group "$NSG" --public-ip-address "$PIP" -o none

echo ">> VM $VM ($SIZE)"
az vm create -g "$RG" -n "$VM" -l "$LOCATION" --size "$SIZE" \
  --image Canonical:ubuntu-24_04-lts:server:latest \
  --nics "$NIC" --admin-username "$ADMIN" \
  --authentication-type all --admin-password "$VM_ADMIN_PASSWORD" --ssh-key-values "$KEY.pub" \
  --os-disk-name "$VM-osdisk" --os-disk-size-gb 64 --storage-sku Premium_LRS -o none
IP=$(az network public-ip show -g "$RG" -n "$PIP" --query ipAddress -o tsv)

echo ">> Bootstrapping VM (docker, swap, fail2ban, config)"
az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
  --scripts @scripts/vm-bootstrap.sh --parameters "$ADMIN" "$DOMAIN" --query "value[0].message" -o tsv

echo ">> GitHub secrets on $REPO"
KNOWN=$(ssh-keyscan -t ed25519 "$IP" 2>/dev/null)
gh secret set AZURE_VM_HOST        -R "$REPO" --body "$IP"
gh secret set AZURE_VM_USER        -R "$REPO" --body "$ADMIN"
gh secret set AZURE_VM_SSH_KEY     -R "$REPO" < "$KEY"
gh secret set AZURE_VM_KNOWN_HOSTS -R "$REPO" --body "$KNOWN"

cat <<MSG

VM ready:  ssh $ADMIN@$IP   (password or key $KEY)
NEXT:
 1. DNS: add A record  odoodemo.emtek.lk -> $IP   (Caddy needs it for the HTTPS certificate)
 2. Upload the Odoo source:  scripts/upload-odoo-src.sh <path-to-odoo-20.0+e-folder> $IP
 3. Push to 20.0-Deploy (or run the workflow) -> image is built and deployed.
 4. Create/restore the 'odoo' database (see DEPLOY.md).
MSG
