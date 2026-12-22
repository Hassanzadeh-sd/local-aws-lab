#!/usr/bin/env bash
# OPTIONAL: install the Kubernetes tools for the kind part of the lab.
# The base installer (scripts/install.sh) covers the emulator part only.
# Docker itself is a system package and must be installed separately.
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$LAB_DIR/bin"
mkdir -p "$BIN"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mNOTE:\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 \
    || die "curl is required. Install it first: sudo apt-get install -y curl"

case "$(uname -m)" in
  x86_64)  DEB_ARCH="amd64" ;;
  aarch64) DEB_ARCH="arm64" ;;
  *) die "Unsupported architecture: $(uname -m)" ;;
esac

if command -v docker >/dev/null 2>&1; then
    log "Docker found - the kind part of the lab is ready to use after this"
else
    warn "Docker is not installed yet - the kind part of the lab needs it"
    warn "(e.g. apt-get install docker.io). The binaries below install"
    warn "anyway, so they are ready once Docker is present."
fi

# ---------------------------------------------------------------------------
# kind (latest release via the GitHub API, pinned fallback)
# ---------------------------------------------------------------------------
KIND_VERSION="$(curl -fsSL \
  https://api.github.com/repos/kubernetes-sigs/kind/releases/latest \
  | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"
if ! printf '%s' "$KIND_VERSION" | grep -Eq '^v[0-9]+(\.[0-9]+)+$'; then
    log "Version lookup failed - falling back to v0.33.0"
    KIND_VERSION="v0.33.0"
fi
log "Installing kind $KIND_VERSION..."
curl -fsSLo "$BIN/kind" \
  "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${DEB_ARCH}"
chmod +x "$BIN/kind"

# ---------------------------------------------------------------------------
# kubectl (latest stable via dl.k8s.io, pinned fallback)
# ---------------------------------------------------------------------------
KUBECTL_VERSION="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
if ! printf '%s' "$KUBECTL_VERSION" | grep -Eq '^v[0-9]+(\.[0-9]+)+$'; then
    log "Version lookup failed - falling back to v1.38.0"
    KUBECTL_VERSION="v1.38.0"
fi
log "Installing kubectl $KUBECTL_VERSION..."
curl -fsSLo "$BIN/kubectl" \
  "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${DEB_ARCH}/kubectl"
chmod +x "$BIN/kubectl"

log "Done. kind and kubectl are in $BIN (on PATH via scripts/env.sh)"
echo "  Next (Docker required):"
echo "    kind create cluster --name cloud-lab"
echo "    kubectl get nodes"
