#!/usr/bin/env bash
# Smoke test: verify the emulator is healthy and S3 operations work.
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "$LAB_DIR/scripts/env.sh"

# Only the emulator's fixed, documented local endpoint is allowed here.
ENDPOINT="https://127.0.0.1:9297"
case "$ENDPOINT" in
  https://127.0.0.1:9297|https://localhost:9297) ;;
  *) echo "refusing unexpected endpoint: $ENDPOINT" >&2; exit 1 ;;
esac
CA="$HOME/.aws/emulator/9297/ca.pem"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mFAIL:\033[0m %s\n' "$*" >&2; exit 1; }

[ -x "$(command -v aws)" ] || fail "aws CLI not found - run scripts/install.sh first"
[ -f "$CA" ] || fail "emulator CA not found - start the emulator first: aws-emulator"

log "Health check: $ENDPOINT/__admin/health"
HEALTH="$(curl -fsS --max-time 5 --cacert "$CA" "$ENDPOINT/__admin/health")" \
  || fail "emulator not reachable on $ENDPOINT (is it running?)"
echo "health: $HEALTH"

log "STS identity"
aws --endpoint-url "$ENDPOINT" sts get-caller-identity

log "S3 smoke test (create, list, delete)"
BUCKET="lab-verify-$$"
aws --endpoint-url "$ENDPOINT" s3 mb "s3://$BUCKET"
aws --endpoint-url "$ENDPOINT" s3 ls | grep "$BUCKET"
aws --endpoint-url "$ENDPOINT" s3 rb "s3://$BUCKET"

log "PASS - local AWS lab is working"
