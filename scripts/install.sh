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

# --force (or LAB_FORCE=1): skip polite waiting - stop unattended-upgrades,
# clear the apt lock, repair interrupted packages, and install immediately.
# Intended for test/throwaway servers, not long-lived machines.
FORCE="${LAB_FORCE:-0}"
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        -h|--help) echo "Usage: install.sh [--force]  (or: LAB_FORCE=1 install.sh)"; exit 0 ;;
        *) echo "Unknown option: $arg (supported: --force)" >&2; exit 1 ;;
    esac
done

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

if [ "$FORCE" = 1 ]; then
    log "FORCE mode enabled - unattended-upgrades will be stopped and the apt lock taken"
fi

# ---------------------------------------------------------------------------
# apt lock handling: fresh servers often run unattended-upgrades at boot,
# which holds the dpkg lock for minutes. Wait politely - and SHOW progress,
# because a silent wait looks like a hang to the user.
# ---------------------------------------------------------------------------
APT_WAIT_SECONDS=1800   # give up after 30 minutes
APT_LOCK_FILES="/var/lib/dpkg/lock-frontend /var/lib/apt/lists/lock /var/cache/apt/archives/lock"

# Standard lock check: probe the real dpkg/apt lock files with fuser when
# available (authoritative), otherwise fall back to process-name matching.
apt_lock_held() {
    if command -v fuser >/dev/null 2>&1; then
        fuser $APT_LOCK_FILES >/dev/null 2>&1
        return $?
    fi
    pgrep -x apt-get >/dev/null 2>&1 || pgrep -x apt >/dev/null 2>&1 \
        || pgrep -x dpkg >/dev/null 2>&1 || pgrep -f unattended-upgr >/dev/null 2>&1
}

# Identify the holder from the lock file itself (PID) when fuser is available.
apt_lock_holder() {
    if command -v fuser >/dev/null 2>&1; then
        printf '%s\n' "$(fuser /var/lib/dpkg/lock-frontend 2>/dev/null)" \
            | tr ' ' '\n' | grep -E '^[0-9]+$' | head -1
    fi
}

# FORCE mode: stop unattended-upgrades, clear the lock, repair interrupted
# packages, and proceed immediately. Test servers only.
force_take_apt_lock() {
    warn "FORCE mode: stopping unattended-upgrades and clearing the apt lock"
    warn "killing apt mid-upgrade can leave packages half-configured -"
    warn "dpkg --configure -a runs afterwards to repair them"
    if [ "$(id -u)" -eq 0 ] || [ -n "$SUDO_CMD" ]; then
        if command -v systemctl >/dev/null 2>&1; then
            if [ "$(id -u)" -eq 0 ]; then
                systemctl stop unattended-upgrades.service 2>/dev/null || true
            else
                $SUDO_CMD systemctl stop unattended-upgrades.service 2>/dev/null || true
            fi
            UNATTENDED_STOPPED=1
        fi
        pkill -f unattended-upgr 2>/dev/null || true
    fi
    pkill -x apt-get 2>/dev/null || true
    pkill -x apt 2>/dev/null || true
    pkill -x dpkg 2>/dev/null || true
    sleep 3
    if apt_lock_held; then sleep 10; fi
    if apt_lock_held; then
        die "Could not clear the apt lock even in FORCE mode. Inspect with:
  ps -fp \$(pgrep -f 'apt-get|dpkg')"
    fi
    log "Repairing any interrupted package configuration (dpkg --configure -a)"
    if [ "$(id -u)" -eq 0 ]; then
        DEBIAN_FRONTEND=noninteractive dpkg --configure -a 2>&1 | tail -2 || true
    elif [ -n "$SUDO_CMD" ]; then
        $SUDO_CMD env DEBIAN_FRONTEND=noninteractive dpkg --configure -a \
            2>&1 | tail -2 || true
    fi
    log "Lock cleared - proceeding with the install"
}

wait_for_apt_lock() {
    apt_lock_held || return 0
    if [ "$FORCE" = 1 ]; then
        force_take_apt_lock
        return 0
    fi
    apt_lock_held || return 0

    local holder info
    holder="$(apt_lock_holder)"
    if [ -n "$holder" ]; then
        info="$(ps -o comm=,etime= -p "$holder" 2>/dev/null | tr -s ' ' | head -1)"
        log "Another apt process holds the dpkg lock: PID $holder (${info:-running})"
    else
        info=""
        log "Another apt process holds the dpkg lock (install 'psmisc' for holder details)"
    fi
    log "This is usually unattended-upgrades on a fresh server - it finishes on its own."
    log "Progress is shown every 10s. Watch it live with: journalctl -f -u unattended-upgrades"

    local elapsed=0
    while apt_lock_held; do
        if [ "$elapsed" -ge "$APT_WAIT_SECONDS" ]; then
            [ -t 2 ] && printf '\r\033[K'
            die "The apt lock is still held after 30 minutes. Let the other apt process
finish, then re-run this script. To watch it:
  journalctl -f -u unattended-upgrades"
        fi
        if [ -t 2 ]; then
            # live one-line countdown, overwritten in place on a terminal
            printf '\r\033[K  waiting for apt lock... %ds elapsed%s' \
                "$elapsed" "${holder:+ (PID $holder)}"
        elif [ $((elapsed % 60)) -eq 0 ]; then
            log "still waiting for the apt lock... ${elapsed}s elapsed"
        fi
        sleep 10
        elapsed=$((elapsed + 10))
    done
    [ -t 2 ] && printf '\r\033[K'
    log "apt lock released after ${elapsed}s - continuing"
}

# Wait for the lock AND tell apt itself to wait (belt and suspenders).
# While apt runs, unattended-upgrades is paused so it cannot re-grab the
# lock mid-install; the EXIT trap restores it when the installer exits.
UNATTENDED_STOPPED=0

suppress_unattended_upgrades() {
    [ "$(id -u)" -eq 0 ] || [ -n "$SUDO_CMD" ] || return 0
    command -v systemctl >/dev/null 2>&1 || return 0
    systemctl is-active --quiet unattended-upgrades.service 2>/dev/null || return 0
    log "Pausing unattended-upgrades.service so it cannot re-grab the apt lock"
    if [ "$(id -u)" -eq 0 ]; then
        systemctl stop unattended-upgrades.service 2>/dev/null || true
    else
        $SUDO_CMD systemctl stop unattended-upgrades.service 2>/dev/null || true
    fi
    UNATTENDED_STOPPED=1
}

restore_unattended_upgrades() {
    if [ "${UNATTENDED_STOPPED:-0}" = "1" ]; then
        log "Restoring unattended-upgrades.service"
        if [ "$(id -u)" -eq 0 ]; then
            systemctl start unattended-upgrades.service 2>/dev/null || true
        elif [ -n "$SUDO_CMD" ]; then
            $SUDO_CMD systemctl start unattended-upgrades.service 2>/dev/null || true
        fi
    fi
}
trap restore_unattended_upgrades EXIT

run_apt() {
    wait_for_apt_lock
    suppress_unattended_upgrades
    log "apt-get $*"
    # Standard non-interactive apt environment: debconf never prompts and
    # needrestart (Ubuntu 22.04+) makes automatic, non-blocking decisions.
    export DEBIAN_FRONTEND=noninteractive
    export NEEDRESTART_MODE=a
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

# ---------------------------------------------------------------------------
# 4) kind + kubectl (static binaries, user-local install). Docker itself is
#    a system package and must be installed separately - the kind part of
#    the lab needs it.
# ---------------------------------------------------------------------------
if command -v docker >/dev/null 2>&1; then
    log "Docker found - installing kind and kubectl"
else
    warn "Docker is not installed yet - the Kubernetes part of the lab needs it"
    warn "(e.g. apt-get install docker.io). The kind and kubectl binaries are"
    warn "installed below anyway, so they are ready once Docker is present."
fi
KIND_VERSION="$(curl -fsSL \
  https://api.github.com/repos/kubernetes-sigs/kind/releases/latest \
  | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"
if ! printf '%s' "$KIND_VERSION" | grep -Eq '^v[0-9]+(\.[0-9]+)+$'; then
    log "Version lookup failed - falling back to v0.33.0"
    KIND_VERSION="v0.33.0"
fi
curl -fsSLo "$BIN/kind" \
  "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${DEB_ARCH}"
chmod +x "$BIN/kind"
KUBECTL_VERSION="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
if ! printf '%s' "$KUBECTL_VERSION" | grep -Eq '^v[0-9]+(\.[0-9]+)+$'; then
    log "Version lookup failed - falling back to v1.38.0"
    KUBECTL_VERSION="v1.38.0"
fi
curl -fsSLo "$BIN/kubectl" \
  "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${DEB_ARCH}/kubectl"
chmod +x "$BIN/kubectl"

log "Done. Next steps:"
echo "  1. aws-emulator          # start the emulator (keep it running)"
echo "  2. source $LAB_DIR/scripts/env.sh"
echo "  3. $LAB_DIR/scripts/verify.sh"
echo "  4. kind create cluster --name cloud-lab   # optional; requires Docker"
