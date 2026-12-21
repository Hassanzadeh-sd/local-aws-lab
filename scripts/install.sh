#!/usr/bin/env bash
# Local AWS Lab installer: AWS Emulator, AWS CLI v2, Terraform.
# Works without root: falls back to extracting the .deb into the repo.
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$LAB_DIR/dist"
BIN="$LAB_DIR/bin"
mkdir -p "$DIST" "$BIN"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }

# ---------------------------------------------------------------------------
# 0) Preflight: curl and unzip are required to fetch and unpack the tools
# ---------------------------------------------------------------------------
if ! command -v curl >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1 && [ "$(id -u)" -eq 0 ]; then
        log "Installing prerequisites (curl, unzip, ca-certificates)"
        apt-get update -qq && apt-get install -y -qq curl unzip ca-certificates
    elif command -v apt-get >/dev/null 2>&1 && command -v sudo >/dev/null 2>&1 \
            && sudo -n true 2>/dev/null; then
        log "Installing prerequisites via sudo (curl, unzip, ca-certificates)"
        sudo apt-get update -qq && sudo apt-get install -y -qq curl unzip ca-certificates
    else
        echo "ERROR: curl and unzip are required but missing, and there is no" \
             "root/sudo access to install them. Install them manually and re-run." >&2
        exit 1
    fi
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
    log "Installing aws-emulator via apt (running as root)"
    # APT::Sandbox::User=root silences the harmless "_apt couldn't access
    # the file" notice when installing from a root-owned directory.
    apt-get install -y -qq -o APT::Sandbox::User=root "$DIST/aws-emulator.deb"
elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    log "Installing aws-emulator via apt (passwordless sudo)"
    sudo apt-get install -y -qq -o APT::Sandbox::User=root "$DIST/aws-emulator.deb"
else
    log "No root access - extracting the .deb into $LAB_DIR/opt"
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
