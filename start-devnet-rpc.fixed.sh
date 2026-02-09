#!/usr/bin/env bash
set -euo pipefail

export PATH="/home/solana/.cargo/bin:/home/solana/.local/share/solana/install/active_release/bin:$PATH"

VALIDATOR_BIN=""
for candidate in \
  /home/solana/.cargo/bin/agave-validator \
  /home/solana/.local/share/solana/install/active_release/bin/agave-validator \
  /home/solana/.local/share/solana/install/active_release/bin/solana-validator

do
  if [[ -x "$candidate" ]]; then
    VALIDATOR_BIN="$candidate"
    break
  fi
done

if [[ -z "$VALIDATOR_BIN" ]]; then
  echo "agave-validator/solana-validator not found" >&2
  exit 1
fi

HELP_TEXT="$("$VALIDATOR_BIN" --help 2>/dev/null || true)"
args=(
  --identity /mnt/solana/validator-keypair.json
  --ledger /mnt/solana/ledger
  --accounts /mnt/solana/accounts
  --snapshots /mnt/solana/snapshots
  --no-voting
  --full-rpc-api
  --rpc-bind-address 0.0.0.0
  --rpc-port 8899
  --entrypoint entrypoint.devnet.solana.com:8001
  --dynamic-port-range 8000-8025
  --enable-rpc-transaction-history
)

if grep -q -- "--enable-cpi-and-log-storage" <<<"$HELP_TEXT"; then
  args+=(--enable-cpi-and-log-storage)
fi

if grep -q -- "--wal-recovery-mode" <<<"$HELP_TEXT"; then
  args+=(--wal-recovery-mode skip_any_corrupted_record)
fi

if "$VALIDATOR_BIN" --no-poh-speed-test --help >/dev/null 2>&1; then
  args+=(--no-poh-speed-test)
fi

exec "$VALIDATOR_BIN" "${args[@]}"
