#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gce_env.sh"

resolve_context

SETUP_SCRIPT="$SCRIPT_DIR/setup_solana_devnet_rpc_gce.sh"
if [[ ! -f "$SETUP_SCRIPT" ]]; then
  echo "Missing setup script: $SETUP_SCRIPT" >&2
  exit 1
fi

if [[ ! -x "$SETUP_SCRIPT" ]]; then
  chmod +x "$SETUP_SCRIPT"
fi

echo "Running setup script:"
print_context
echo

exec "$SETUP_SCRIPT"
