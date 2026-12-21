#!/usr/bin/env bash
# Local AWS Lab installer: AWS Emulator, AWS CLI v2, Terraform.
# Works without root: falls back to extracting the .deb into the repo.
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$LAB_DIR/dist"
BIN="$LAB_DIR/bin"
mkdir -p "$DIST" "$BIN"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mNOTE:\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Privilege detection: root > passwordless sudo > sudo with password >
# fully rootless. System packages via apt are only touched when a privilege
# path exists; AWS CLI and Terraform always install user-locally.
# ---------------------------------------------------------------------------
SUDO_CMD=""
if [ "$(id -u)" -eq 0 ]; then
    log "Running as root - system-wide installs allowed"
elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    SUDO_CMD="sudo"
    log "Using passwordless sudo for system packages"
elif command -v sudo >/dev/null 2>&1; then
    log "This installer needs sudo once, to install system packages"
    log "You may be asked for your password now"
    if sudo -v; then
        SUDO_CMD="sudo"
        log "sudo credentials accepted"
    else
        warn "sudo was not granted - continuing WITHOUT system package installs"
    fi
else
    warn "No sudo on this machine - continuing WITHOUT system package installs"
fi

# ---------------------------------------------------------------------------
# apt lock handling: fresh servers often run unattended-upgrades at boot,
# which holds the dpkg lock for minutes. Wait politely instead of failing.
# ---------------------------------------------------------------------------
wait_for_apt_lock() {
    command -v pgrep >/dev/null 2>&1 || return 0
    if pgrep -x apt-get >/dev/null 2>&1 || pgrep -x apt >/dev/null 2>&1 \
            || pgrep -x dpkg >/dev/null 2>&1 \
            || pgrep -f unattended-upgr >/dev/null 2>&1; then
        log "Another apt/dpkg process is running (often unattended-upgrades"
        log "on a fresh server) - waiting for it to release the lock..."
    fi
    local i
    for i in $(seq 1 60); do
        pgrep -x apt-get >/dev/null 2>&1 || pgrep -x apt >/dev/null 2>&1 \
            || pgrep -x dpkg >/dev/null 2>&1 \
            || pgrep -f unattended-upgr >/dev/null 2>&1 || return 0
        sleep 10
    done
    die "The apt/dpkg lock is still held after 10 minutes. Let the other
apt process finish, then re-run this script."
}

# Wait for the lock AND tell apt itself to wait (belt and suspenders)
run_apt() {
    wait_for_apt_lock
    if [ "$(id -u)" -eq 0 ]; then
        apt-get -o DPkg::Lock::Timeout=600 "$@"
    else
        $SUDO_CMD apt-get -o DPkg::Lock::Timeout=600 "$@"
    fi
}

# ---------------------------------------------------------------------------
# 0) Preflight: curl and unzip are required to fetch and unpack the tools
# ---------------------------------------------------------------------------
if ! command -v curl >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
    if ! command -v apt-get >/dev/null 2>&1; then
        die "curl/unzip are missing and this is not an apt-based system.
Install curl and unzip manually, then re-run this script."
    fi
    if [ -z "$SUDO_CMD" ] && [ "$(id -u)" -ne 0 ]; then
        die "curl/unzip are missing and there is no sudo to install them.
Run this once yourself, then re-run this script:
  sudo apt-get update && sudo apt-get install -y curl unzip ca-certificates"
    fi
    log "Installing prerequisites (curl, unzip, ca-certificates)"
    run_apt update -qq && run_apt install -y -qq curl unzip ca-certificates
fi

case "$(uname -m)" in
  x86_64)  DEB_ARCH="amd64";  AWS_ARCH="x86_64" ;;
  aarch64) DEB_ARCH="arm64";  AWS_ARCH="aarch64" ;;
  *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

# ---------------------------------------------------------------------------
# 1) AWS Emulator (official .deb). The amd64 URL is verified; arm64 follows
#    the same package naming scheme.
# ---------------------------------------------------------------------------
EMU_URL="https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest/aws-emulator_${DEB_ARCH}.deb"
log "Downloading AWS Emulator (${DEB_ARCH})..."
curl -fsSLo "$DIST/aws-emulator.deb" "$EMU_URL"

if [ "$(id -u)" -eq 0 ]; then
    log "Installing aws-emulator via apt (system-wide)"
    run_apt install -y -qq -o APT::Sandbox::User=root "$DIST/aws-emulator.deb"
elif [ -n "$SUDO_CMD" ] && command -v apt-get >/dev/null 2>&1; then
    log "Installing aws-emulator via apt (system-wide, using sudo)"
    run_apt install -y -qq -o APT::Sandbox::User=root "$DIST/aws-emulator.deb"
else
    log "Installing aws-emulator user-locally (no root/sudo used)"
    mkdir -p "$LAB_DIR/opt"
    dpkg -x "$DIST/aws-emulator.deb" "$LAB_DIR/opt"
    EMU_BIN="$LAB_DIR/opt/opt/aws-emulator/bin/aws-emulator"
    printf '%s\n' "$EMU_BIN" > "$LAB_DIR/.emulator_path"
    chmod +x "$EMU_BIN"
fi

# ---------------------------------------------------------------------------
# 2) AWS CLI v2 (user-local install, no root)
# ---------------------------------------------------------------------------
log "Installing AWS CLI v2..."
curl -fsSLo "$DIST/awscliv2.zip" \
  "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}.zip"
unzip -q -o "$DIST/awscliv2.zip" -d "$DIST/awscli-dist"
"$DIST/awscli-dist/aws/install" --install-dir "$LAB_DIR/aws-cli" \
  --bin-dir "$BIN" --update

# ---------------------------------------------------------------------------
# 3) Terraform (latest stable, user-local install)
# ---------------------------------------------------------------------------
log "Installing Terraform..."
TF_VERSION="$(curl -fsS \
  https://api.releases.hashicorp.com/v1/releases/terraform/latest \
  | sed -n 's/.*"version":"\([^"]*\)".*/\1/p' | head -1)"
# HashiCorp names archives amd64/arm64 - not the AWS CLI's x86_64/aarch64
if ! printf '%s' "$TF_VERSION" | grep -Eq '^[0-9]+(\.[0-9]+)+$'; then
    log "Version lookup failed - falling back to 1.9.8"
    TF_VERSION="1.9.8"
fi
curl -fsSLo "$DIST/terraform.zip" \
  "https://releases.hashicorp.com/terraform/${TF_VERSION}/terraform_${TF_VERSION}_linux_${DEB_ARCH}.zip"
unzip -q -o "$DIST/terraform.zip" -d "$BIN"

log "Done. Next steps:"
echo "  1. aws-emulator          # start the emulator (keep it running)"
echo "  2. source $LAB_DIR/scripts/env.sh"
echo "  3. $LAB_DIR/scripts/verify.sh"
