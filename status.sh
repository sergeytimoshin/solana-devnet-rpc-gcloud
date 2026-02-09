#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gce_env.sh"

resolve_context

echo "Status target:"
print_context
echo

if ! instance_exists; then
  echo "Instance not found."
  exit 1
fi

STATUS="$(instance_status)"
EXTERNAL_IP="$(instance_external_ip)"
echo "Instance status: ${STATUS:-unknown}"
echo "External IP:     ${EXTERNAL_IP:-<none>}"
echo

echo "Compute summary:"
gcloud compute instances describe "$INSTANCE_NAME" \
  --project "$PROJECT_ID" \
  --zone "$ZONE" \
  --format='table(name,status,machineType.basename(),networkInterfaces[0].networkIP,networkInterfaces[0].accessConfigs[0].natIP)'
echo

echo "Remote service snapshot:"
if gcloud compute ssh "$INSTANCE_NAME" --project "$PROJECT_ID" --zone "$ZONE" --command "echo ssh-ok" >/dev/null 2>&1; then
  gcloud compute ssh "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --command "sudo bash -lc 'echo google-startup-scripts=\$(systemctl is-active google-startup-scripts || true); if systemctl list-unit-files | grep -q \"^solana-devnet-rpc.service\"; then echo solana-devnet-rpc=\$(systemctl is-active solana-devnet-rpc || true); ss -lntup | grep -E \"8899|8900|8000|8001|8025\" || true; else echo solana-devnet-rpc=not-created-yet; fi'"
else
  echo "SSH is not available yet."
fi
echo

if [[ -n "$EXTERNAL_IP" ]]; then
  echo "Public RPC getHealth:"
  curl -sS -m 8 "http://${EXTERNAL_IP}:8899" \
    -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","id":1,"method":"getHealth"}' || true
  echo
fi
