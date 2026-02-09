#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gce_env.sh"

DELETE_ALL=0
ASSUME_YES=0

usage() {
  cat <<'EOF'
Usage: ./destroy.sh [--all] [--yes]

Deletes the RPC VM instance.

Options:
  --all   Also delete ledger disk, static IP, and firewall rules.
  --yes   Skip confirmation prompts.
  -h, --help
EOF
}

confirm() {
  local prompt="$1"
  local answer
  read -r -p "$prompt [y/N] " answer || true
  answer="$(printf '%s' "${answer:-}" | tr '[:upper:]' '[:lower:]')"
  [[ "$answer" == "y" || "$answer" == "yes" ]]
}

for arg in "$@"; do
  case "$arg" in
    --all) DELETE_ALL=1 ;;
    --yes) ASSUME_YES=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      usage
      exit 1
      ;;
  esac
done

resolve_context

if [[ "$ASSUME_YES" -ne 1 && ! -t 0 ]]; then
  echo "Non-interactive shell detected. Re-run with --yes." >&2
  exit 1
fi

echo "Destroy target:"
print_context
if [[ "$DELETE_ALL" -eq 1 ]]; then
  echo "Mode:         full cleanup (--all)"
else
  echo "Mode:         instance only"
fi
echo

if [[ "$ASSUME_YES" -ne 1 ]]; then
  if ! confirm "Proceed with delete?"; then
    echo "Cancelled."
    exit 0
  fi
fi

if instance_exists; then
  gcloud compute instances delete "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --quiet
  echo "Deleted instance: $INSTANCE_NAME"
else
  echo "Instance not found: $INSTANCE_NAME"
fi

if [[ "$DELETE_ALL" -eq 1 ]]; then
  if gcloud compute disks describe "$LEDGER_DISK_NAME" --project "$PROJECT_ID" --zone "$ZONE" >/dev/null 2>&1; then
    gcloud compute disks delete "$LEDGER_DISK_NAME" \
      --project "$PROJECT_ID" \
      --zone "$ZONE" \
      --quiet
    echo "Deleted disk: $LEDGER_DISK_NAME"
  else
    echo "Disk not found: $LEDGER_DISK_NAME"
  fi

  if gcloud compute addresses describe "$ADDRESS_NAME" --project "$PROJECT_ID" --region "$REGION" >/dev/null 2>&1; then
    gcloud compute addresses delete "$ADDRESS_NAME" \
      --project "$PROJECT_ID" \
      --region "$REGION" \
      --quiet
    echo "Deleted static IP: $ADDRESS_NAME"
  else
    echo "Static IP not found: $ADDRESS_NAME"
  fi

  if gcloud compute firewall-rules describe "$SSH_FIREWALL_RULE" --project "$PROJECT_ID" >/dev/null 2>&1; then
    gcloud compute firewall-rules delete "$SSH_FIREWALL_RULE" --project "$PROJECT_ID" --quiet
    echo "Deleted firewall rule: $SSH_FIREWALL_RULE"
  else
    echo "Firewall rule not found: $SSH_FIREWALL_RULE"
  fi

  if gcloud compute firewall-rules describe "$RPC_FIREWALL_RULE" --project "$PROJECT_ID" >/dev/null 2>&1; then
    gcloud compute firewall-rules delete "$RPC_FIREWALL_RULE" --project "$PROJECT_ID" --quiet
    echo "Deleted firewall rule: $RPC_FIREWALL_RULE"
  else
    echo "Firewall rule not found: $RPC_FIREWALL_RULE"
  fi
fi

echo "Done."
