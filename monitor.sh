#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gce_env.sh"

MODE="auto"

usage() {
  cat <<'EOF'
Usage: ./monitor.sh [--startup | --rpc]

Follow VM logs.

Options:
  --startup  Always follow startup script logs.
  --rpc      Always follow solana-devnet-rpc logs.
  -h, --help
EOF
}

for arg in "$@"; do
  case "$arg" in
    --startup) MODE="startup" ;;
    --rpc) MODE="rpc" ;;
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

if ! instance_exists; then
  echo "Instance not found: $INSTANCE_NAME"
  exit 1
fi

if [[ "$MODE" == "auto" ]]; then
  if gcloud compute ssh "$INSTANCE_NAME" --project "$PROJECT_ID" --zone "$ZONE" \
    --command "sudo systemctl list-unit-files | grep -q '^solana-devnet-rpc.service'" >/dev/null 2>&1; then
    MODE="rpc"
  else
    MODE="startup"
  fi
fi

if [[ "$MODE" == "rpc" ]]; then
  echo "Following solana-devnet-rpc logs..."
  exec gcloud compute ssh "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --command "sudo journalctl -u solana-devnet-rpc -f --no-pager"
fi

echo "Following startup logs..."
exec gcloud compute ssh "$INSTANCE_NAME" \
  --project "$PROJECT_ID" \
  --zone "$ZONE" \
  --command "sudo journalctl -u google-startup-scripts -f --no-pager"
