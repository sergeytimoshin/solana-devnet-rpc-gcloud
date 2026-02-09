#!/usr/bin/env bash

# Shared environment and helpers for Solana Devnet RPC GCE scripts.

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

is_unset_value() {
  local value="${1:-}"
  [[ -z "$value" || "$value" == "(unset)" || "$value" == "None" ]]
}

resolve_context() {
  need_cmd gcloud

  PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || true)}"
  if is_unset_value "$PROJECT_ID"; then
    echo "PROJECT_ID is required. Set PROJECT_ID or configure gcloud default project." >&2
    exit 1
  fi

  ZONE="${ZONE:-$(gcloud config get-value compute/zone 2>/dev/null || true)}"
  if is_unset_value "$ZONE"; then
    echo "ZONE is required. Set ZONE or configure gcloud default compute zone." >&2
    exit 1
  fi

  INSTANCE_NAME="${INSTANCE_NAME:-solana-devnet-rpc}"
  NETWORK="${NETWORK:-default}"
  NETWORK_TAG="${NETWORK_TAG:-solana-devnet-rpc}"
  FIREWALL_RULE_PREFIX="${FIREWALL_RULE_PREFIX:-allow-solanarpc}"
  SSH_FIREWALL_RULE="${SSH_FIREWALL_RULE:-${FIREWALL_RULE_PREFIX}-ssh}"
  RPC_FIREWALL_RULE="${RPC_FIREWALL_RULE:-${FIREWALL_RULE_PREFIX}-rpc}"
  ALLOWED_RPC_CIDR="${ALLOWED_RPC_CIDR:-0.0.0.0/0}"
  LEDGER_DISK_NAME="${LEDGER_DISK_NAME:-${INSTANCE_NAME}-ledger}"
  ADDRESS_NAME="${ADDRESS_NAME:-${INSTANCE_NAME}-ip}"
  REGION="${REGION:-${ZONE%-*}}"

  export PROJECT_ID
  export ZONE
  export REGION
  export INSTANCE_NAME
  export NETWORK
  export NETWORK_TAG
  export FIREWALL_RULE_PREFIX
  export SSH_FIREWALL_RULE
  export RPC_FIREWALL_RULE
  export ALLOWED_RPC_CIDR
  export LEDGER_DISK_NAME
  export ADDRESS_NAME
}

instance_exists() {
  gcloud compute instances describe "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" >/dev/null 2>&1
}

instance_status() {
  gcloud compute instances describe "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --format='value(status)' 2>/dev/null || true
}

instance_external_ip() {
  gcloud compute instances describe "$INSTANCE_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --format='value(networkInterfaces[0].accessConfigs[0].natIP)' 2>/dev/null || true
}

print_context() {
  echo "Project:      $PROJECT_ID"
  echo "Zone:         $ZONE"
  echo "Instance:     $INSTANCE_NAME"
}
