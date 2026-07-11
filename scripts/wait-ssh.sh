#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

attempts="${1:-720}"

echo "Waiting for macOS guest SSH (up to $((attempts * 10 / 60)) minutes)..."
echo "Tip: watch install progress with: docker logs -f ${DOCKER_OSX_CONTAINER:-docker-osx-local-build-box}"

if wait_for_ssh "${attempts}"; then
  echo ""
  echo "SSH is ready."
  echo "Next: bash ./scripts/provision-guest.sh"
  exit 0
fi

echo ""
echo "SSH still not available." >&2
echo "Run diagnostics: bash ./scripts/diagnose-vm.sh" >&2
exit 1
