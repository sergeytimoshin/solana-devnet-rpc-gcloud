#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/gce_env.sh"

WAIT_MODE=0
MAX_ATTEMPTS=120
SLEEP_SECONDS=5

usage() {
  cat <<'EOF'
Usage: ./health.sh [--wait] [--max-attempts N] [--sleep SECONDS]

Checks public RPC getHealth endpoint for the instance.

Exit codes:
  0 = healthy ("result":"ok")
  1 = endpoint unreachable
  2 = endpoint reachable but reports not healthy yet
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --wait)
      WAIT_MODE=1
      shift
      ;;
    --max-attempts)
      MAX_ATTEMPTS="${2:-}"
      shift 2
      ;;
    --sleep)
      SLEEP_SECONDS="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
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

EXTERNAL_IP="$(instance_external_ip)"
if [[ -z "$EXTERNAL_IP" ]]; then
  echo "Instance has no external IP yet."
  exit 1
fi

URL="http://${EXTERNAL_IP}:8899"
PAYLOAD='{"jsonrpc":"2.0","id":1,"method":"getHealth"}'

attempt=1
while :; do
  RESPONSE="$(curl -sS -m 10 "$URL" -H 'Content-Type: application/json' -d "$PAYLOAD" 2>/dev/null || true)"
  NOW="$(date '+%Y-%m-%d %H:%M:%S')"

  if [[ -n "$RESPONSE" ]]; then
    echo "[$NOW] attempt=$attempt response=$RESPONSE"
    if printf '%s' "$RESPONSE" | grep -q '"result":"ok"'; then
      exit 0
    fi
    if [[ "$WAIT_MODE" -ne 1 ]]; then
      exit 2
    fi
  else
    echo "[$NOW] attempt=$attempt endpoint not reachable yet ($URL)"
    if [[ "$WAIT_MODE" -ne 1 ]]; then
      exit 1
    fi
  fi

  if [[ "$attempt" -ge "$MAX_ATTEMPTS" ]]; then
    echo "Timed out after $MAX_ATTEMPTS attempts."
    exit 1
  fi

  attempt=$((attempt + 1))
  sleep "$SLEEP_SECONDS"
done
