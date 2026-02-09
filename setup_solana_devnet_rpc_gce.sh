#!/usr/bin/env bash
set -euo pipefail

# Provision a Google Compute Engine VM that runs a Solana Devnet RPC node.
#
# Usage:
#   chmod +x setup_solana_devnet_rpc_gce.sh
#   PROJECT_ID="my-gcp-project" ZONE="us-central1-a" ./setup_solana_devnet_rpc_gce.sh
#
# Optional environment variables:
#   INSTANCE_NAME          (default: solana-devnet-rpc)
#   MACHINE_TYPE           (default: n2-standard-16)
#   BOOT_DISK_SIZE_GB      (default: 200)
#   BOOT_DISK_TYPE         (default: pd-ssd)
#   LEDGER_DISK_SIZE_GB    (default: 2000)
#   LEDGER_DISK_TYPE       (default: pd-ssd)
#   LEDGER_DISK_NAME       (default: <INSTANCE_NAME>-ledger)
#   NETWORK                (default: default)
#   SUBNET                 (default: empty -> auto)
#   NETWORK_TAG            (default: solana-devnet-rpc)
#   FIREWALL_RULE_PREFIX   (default: allow-solanarpc)
#   ALLOWED_SSH_CIDR       (default: 0.0.0.0/0)
#   ALLOWED_RPC_CIDR       (default: 0.0.0.0/0)
#   CREATE_STATIC_IP       (default: true)
#   ADDRESS_NAME           (default: <INSTANCE_NAME>-ip)
#   SOLANA_CHANNEL         (default: stable)
#   RUST_LOG               (default: solana=info)
#   SERVICE_ACCOUNT        (default: empty -> Compute Engine default SA)
#   SCOPES                 (default: https://www.googleapis.com/auth/cloud-platform)

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

region_from_zone() {
  local zone="$1"
  echo "${zone%-*}"
}

is_true() {
  local value
  value="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  case "$value" in
    1|true|yes|y) return 0 ;;
    *) return 1 ;;
  esac
}

need_cmd gcloud

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || true)}"
if [[ -z "$PROJECT_ID" ]]; then
  echo "PROJECT_ID is required. Set PROJECT_ID or configure gcloud default project." >&2
  exit 1
fi

ZONE="${ZONE:-$(gcloud config get-value compute/zone 2>/dev/null || true)}"
if [[ -z "$ZONE" ]]; then
  echo "ZONE is required. Set ZONE or configure gcloud default compute zone." >&2
  exit 1
fi

INSTANCE_NAME="${INSTANCE_NAME:-solana-devnet-rpc}"
MACHINE_TYPE="${MACHINE_TYPE:-n2-standard-16}"
BOOT_DISK_SIZE_GB="${BOOT_DISK_SIZE_GB:-200}"
BOOT_DISK_TYPE="${BOOT_DISK_TYPE:-pd-ssd}"
LEDGER_DISK_SIZE_GB="${LEDGER_DISK_SIZE_GB:-2000}"
LEDGER_DISK_TYPE="${LEDGER_DISK_TYPE:-pd-ssd}"
LEDGER_DISK_NAME="${LEDGER_DISK_NAME:-${INSTANCE_NAME}-ledger}"
NETWORK="${NETWORK:-default}"
SUBNET="${SUBNET:-}"
NETWORK_TAG="${NETWORK_TAG:-solana-devnet-rpc}"
FIREWALL_RULE_PREFIX="${FIREWALL_RULE_PREFIX:-allow-solanarpc}"
SSH_FIREWALL_RULE="${SSH_FIREWALL_RULE:-${FIREWALL_RULE_PREFIX}-ssh}"
RPC_FIREWALL_RULE="${RPC_FIREWALL_RULE:-${FIREWALL_RULE_PREFIX}-rpc}"
ALLOWED_SSH_CIDR="${ALLOWED_SSH_CIDR:-0.0.0.0/0}"
ALLOWED_RPC_CIDR="${ALLOWED_RPC_CIDR:-0.0.0.0/0}"
CREATE_STATIC_IP="${CREATE_STATIC_IP:-true}"
ADDRESS_NAME="${ADDRESS_NAME:-${INSTANCE_NAME}-ip}"
SOLANA_CHANNEL="${SOLANA_CHANNEL:-stable}"
RUST_LOG="${RUST_LOG:-solana=info}"
SERVICE_ACCOUNT="${SERVICE_ACCOUNT:-}"
SCOPES="${SCOPES:-https://www.googleapis.com/auth/cloud-platform}"
REGION="$(region_from_zone "$ZONE")"

if gcloud compute instances describe "$INSTANCE_NAME" --project "$PROJECT_ID" --zone "$ZONE" >/dev/null 2>&1; then
  echo "Instance $INSTANCE_NAME already exists in $PROJECT_ID/$ZONE." >&2
  exit 1
fi

echo "Project:       $PROJECT_ID"
echo "Zone:          $ZONE"
echo "Instance:      $INSTANCE_NAME"
echo "Machine type:  $MACHINE_TYPE"
echo "Ledger disk:   $LEDGER_DISK_NAME (${LEDGER_DISK_SIZE_GB}GB, ${LEDGER_DISK_TYPE})"
echo "Network tag:   $NETWORK_TAG"
echo "RPC CIDR:      $ALLOWED_RPC_CIDR"

echo "Ensuring ledger disk exists..."
if ! gcloud compute disks describe "$LEDGER_DISK_NAME" --project "$PROJECT_ID" --zone "$ZONE" >/dev/null 2>&1; then
  gcloud compute disks create "$LEDGER_DISK_NAME" \
    --project "$PROJECT_ID" \
    --zone "$ZONE" \
    --size "${LEDGER_DISK_SIZE_GB}GB" \
    --type "$LEDGER_DISK_TYPE"
else
  echo "Disk $LEDGER_DISK_NAME already exists; reusing it."
fi

echo "Ensuring firewall rules exist..."
if ! gcloud compute firewall-rules describe "$SSH_FIREWALL_RULE" --project "$PROJECT_ID" >/dev/null 2>&1; then
  gcloud compute firewall-rules create "$SSH_FIREWALL_RULE" \
    --project "$PROJECT_ID" \
    --network "$NETWORK" \
    --direction INGRESS \
    --action ALLOW \
    --rules tcp:22 \
    --source-ranges "$ALLOWED_SSH_CIDR" \
    --target-tags "$NETWORK_TAG"
else
  echo "Firewall rule $SSH_FIREWALL_RULE already exists; leaving as-is."
fi

if ! gcloud compute firewall-rules describe "$RPC_FIREWALL_RULE" --project "$PROJECT_ID" >/dev/null 2>&1; then
  gcloud compute firewall-rules create "$RPC_FIREWALL_RULE" \
    --project "$PROJECT_ID" \
    --network "$NETWORK" \
    --direction INGRESS \
    --action ALLOW \
    --rules tcp:8899,tcp:8900,tcp:8000-8025,udp:8000-8025 \
    --source-ranges "$ALLOWED_RPC_CIDR" \
    --target-tags "$NETWORK_TAG"
else
  echo "Firewall rule $RPC_FIREWALL_RULE already exists; leaving as-is."
fi

gcloud compute firewall-rules update "$RPC_FIREWALL_RULE" \
  --project "$PROJECT_ID" \
  --allow tcp:8899,tcp:8900,tcp:8000-8025,udp:8000-8025 \
  --source-ranges "$ALLOWED_RPC_CIDR" \
  --target-tags "$NETWORK_TAG" >/dev/null

ADDRESS_ARGS=()
if is_true "$CREATE_STATIC_IP"; then
  echo "Ensuring static external IP exists..."
  if ! gcloud compute addresses describe "$ADDRESS_NAME" --project "$PROJECT_ID" --region "$REGION" >/dev/null 2>&1; then
    gcloud compute addresses create "$ADDRESS_NAME" \
      --project "$PROJECT_ID" \
      --region "$REGION"
  fi

  STATIC_IP="$(gcloud compute addresses describe "$ADDRESS_NAME" --project "$PROJECT_ID" --region "$REGION" --format='value(address)')"
  if [[ -z "$STATIC_IP" ]]; then
    echo "Failed to resolve static IP from address resource $ADDRESS_NAME" >&2
    exit 1
  fi
  ADDRESS_ARGS=(--address "$STATIC_IP")
fi

STARTUP_SCRIPT="$(mktemp)"
trap 'rm -f "$STARTUP_SCRIPT"' EXIT

cat >"$STARTUP_SCRIPT" <<'__GCE_STARTUP__'
#!/usr/bin/env bash
set -euo pipefail

log() { echo "[$(date -Is)] $*"; }

meta() {
  curl -fsS -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/attributes/$1"
}

SOLANA_CHANNEL="$(meta solana-channel || true)"
RUST_LOG="$(meta rust-log || true)"
SOLANA_CHANNEL="${SOLANA_CHANNEL:-stable}"
RUST_LOG="${RUST_LOG:-solana=info}"

LEDGER_DEVICE="/dev/disk/by-id/google-solana-ledger"
MOUNT_ROOT="/mnt/solana"

log "Installing OS packages..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl wget jq lz4 unzip ca-certificates

log "Preparing solana user..."
id -u solana >/dev/null 2>&1 || useradd -m -s /bin/bash solana

log "Waiting for attached ledger disk..."
for _ in $(seq 1 60); do
  if [[ -b "$LEDGER_DEVICE" ]]; then
    break
  fi
  sleep 2
done

if [[ ! -b "$LEDGER_DEVICE" ]]; then
  log "Ledger device not found: $LEDGER_DEVICE"
  exit 1
fi

if ! blkid "$LEDGER_DEVICE" >/dev/null 2>&1; then
  log "Formatting ledger device $LEDGER_DEVICE as ext4..."
  mkfs.ext4 -F "$LEDGER_DEVICE"
fi

mkdir -p "$MOUNT_ROOT"
if ! grep -q "$LEDGER_DEVICE" /etc/fstab; then
  echo "$LEDGER_DEVICE $MOUNT_ROOT ext4 defaults,nofail,discard 0 2" >> /etc/fstab
fi
mountpoint -q "$MOUNT_ROOT" || mount "$MOUNT_ROOT"

mkdir -p "$MOUNT_ROOT/ledger" "$MOUNT_ROOT/accounts" "$MOUNT_ROOT/snapshots"
chown -R solana:solana "$MOUNT_ROOT"

log "Applying kernel tuning..."
cat >/etc/sysctl.d/99-solana-rpc.conf <<'__SYSCTL__'
fs.file-max = 2000000
vm.max_map_count = 1000000
net.core.rmem_max = 134217728
net.core.wmem_max = 134217728
__SYSCTL__
sysctl --system

log "Installing Solana/Agave binaries (${SOLANA_CHANNEL})..."
su - solana -c "curl -sSfL https://release.anza.xyz/${SOLANA_CHANNEL}/install | sh"

SOLANA_BIN_DIR="/home/solana/.local/share/solana/install/active_release/bin"
if [[ ! -x "$SOLANA_BIN_DIR/solana-keygen" ]]; then
  log "solana-keygen not found after install in $SOLANA_BIN_DIR"
  exit 1
fi

find_validator_bin() {
  local candidate
  for candidate in \
    /home/solana/.cargo/bin/agave-validator \
    "$SOLANA_BIN_DIR/agave-validator" \
    "$SOLANA_BIN_DIR/solana-validator"
  do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

VALIDATOR_BIN="$(find_validator_bin || true)"
if [[ -z "$VALIDATOR_BIN" ]]; then
  log "Validator binary not found in release channel ${SOLANA_CHANNEL}; building agave-validator via cargo..."
  apt-get install -y build-essential pkg-config libssl-dev clang cmake libudev-dev protobuf-compiler git llvm-14 libclang-14-dev
  su - solana -c "curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal"

  if [[ -f /usr/lib/llvm-14/lib/libclang-14.so.1 && ! -e /usr/lib/llvm-14/lib/libclang.so ]]; then
    ln -sf /usr/lib/llvm-14/lib/libclang-14.so.1 /usr/lib/llvm-14/lib/libclang.so
  fi

  SOLANA_VERSION="$("$SOLANA_BIN_DIR/solana" --version | awk '{print $2}' || true)"
  if [[ -z "$SOLANA_VERSION" ]]; then
    SOLANA_VERSION="3.1.8"
  fi
  log "Installing agave-validator ${SOLANA_VERSION} (this can take a while)..."
  if ! su - solana -c "set -euo pipefail; source /home/solana/.cargo/env; export LLVM_CONFIG_PATH=/usr/bin/llvm-config-14; export LIBCLANG_PATH=/usr/lib/llvm-14/lib; export CARGO_TARGET_DIR=/home/solana/.cargo/target-agave-validator; CARGO_NET_GIT_FETCH_WITH_CLI=true cargo install agave-validator --version ${SOLANA_VERSION} --locked --force"; then
    log "agave-validator ${SOLANA_VERSION} not available on crates.io; installing latest published agave-validator instead..."
    su - solana -c "set -euo pipefail; source /home/solana/.cargo/env; export LLVM_CONFIG_PATH=/usr/bin/llvm-config-14; export LIBCLANG_PATH=/usr/lib/llvm-14/lib; export CARGO_TARGET_DIR=/home/solana/.cargo/target-agave-validator; CARGO_NET_GIT_FETCH_WITH_CLI=true cargo install agave-validator --locked --force"
  fi
fi

if [[ ! -f "$MOUNT_ROOT/validator-keypair.json" ]]; then
  log "Generating validator identity keypair..."
  su - solana -c "PATH=$SOLANA_BIN_DIR:\$PATH solana-keygen new --outfile $MOUNT_ROOT/validator-keypair.json --no-bip39-passphrase"
fi

cat >/home/solana/start-devnet-rpc.sh <<'__RPC_RUNNER__'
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
__RPC_RUNNER__

chown solana:solana /home/solana/start-devnet-rpc.sh
chmod 0755 /home/solana/start-devnet-rpc.sh

cat >/etc/default/solana-devnet-rpc <<__RPC_ENV__
RUST_LOG=$RUST_LOG
__RPC_ENV__

cat >/etc/systemd/system/solana-devnet-rpc.service <<'__RPC_SERVICE__'
[Unit]
Description=Solana Devnet RPC Node
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=solana
Group=solana
EnvironmentFile=/etc/default/solana-devnet-rpc
ExecStart=/home/solana/start-devnet-rpc.sh
Restart=always
RestartSec=5
LimitNOFILE=2000000
LimitNPROC=2000000
LimitMEMLOCK=infinity

[Install]
WantedBy=multi-user.target
__RPC_SERVICE__

log "Enabling and starting service..."
systemctl daemon-reload
systemctl enable solana-devnet-rpc.service
systemctl restart solana-devnet-rpc.service

log "Startup script completed."
__GCE_STARTUP__

INSTANCE_CREATE_ARGS=(
  compute instances create "$INSTANCE_NAME"
  --project "$PROJECT_ID"
  --zone "$ZONE"
  --machine-type "$MACHINE_TYPE"
  --network "$NETWORK"
  --tags "$NETWORK_TAG"
  --boot-disk-size "${BOOT_DISK_SIZE_GB}GB"
  --boot-disk-type "$BOOT_DISK_TYPE"
  --image-family ubuntu-2204-lts
  --image-project ubuntu-os-cloud
  --metadata-from-file "startup-script=$STARTUP_SCRIPT"
  --metadata "solana-channel=$SOLANA_CHANNEL,rust-log=$RUST_LOG"
  --disk "name=${LEDGER_DISK_NAME},device-name=solana-ledger,mode=rw,boot=no,auto-delete=no"
)

if [[ -n "$SUBNET" ]]; then
  INSTANCE_CREATE_ARGS+=(--subnet "$SUBNET")
fi

if [[ -n "$SERVICE_ACCOUNT" ]]; then
  INSTANCE_CREATE_ARGS+=(--service-account "$SERVICE_ACCOUNT")
fi

if [[ -n "$SCOPES" ]]; then
  INSTANCE_CREATE_ARGS+=(--scopes "$SCOPES")
fi

if ((${#ADDRESS_ARGS[@]} > 0)); then
  INSTANCE_CREATE_ARGS+=("${ADDRESS_ARGS[@]}")
fi

echo "Creating instance..."
gcloud "${INSTANCE_CREATE_ARGS[@]}"

EXTERNAL_IP="$(gcloud compute instances describe "$INSTANCE_NAME" --project "$PROJECT_ID" --zone "$ZONE" --format='value(networkInterfaces[0].accessConfigs[0].natIP)')"

echo
echo "Provisioning started. VM startup script will continue installing/running Solana after boot."
echo "Instance:      $INSTANCE_NAME"
echo "Zone:          $ZONE"
echo "External IP:   ${EXTERNAL_IP:-<pending>}"
echo
echo "Useful commands:"
echo "  gcloud compute ssh $INSTANCE_NAME --project $PROJECT_ID --zone $ZONE"
echo "  gcloud compute ssh $INSTANCE_NAME --project $PROJECT_ID --zone $ZONE --command 'sudo systemctl status solana-devnet-rpc --no-pager'"
echo "  gcloud compute ssh $INSTANCE_NAME --project $PROJECT_ID --zone $ZONE --command 'sudo journalctl -u solana-devnet-rpc -f'"
echo "  curl http://${EXTERNAL_IP:-<EXTERNAL_IP>}:8899 -H 'Content-Type: application/json' -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"getHealth\"}'"
