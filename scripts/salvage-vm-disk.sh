#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

if ! docker ps -a --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
  echo "Container ${DOCKER_OSX_CONTAINER} not found."
  exit 1
fi

DEST="${OSX_STORAGE_PATH}/mac_hdd_ng.img"
mkdir -p "${OSX_STORAGE_PATH}"

echo "Attempting to copy VM disk from stopped container..."
if docker cp "${DOCKER_OSX_CONTAINER}:/home/arch/OSX-KVM/mac_hdd_ng.img" "${DEST}" 2>/dev/null; then
  ls -lh "${DEST}"
  echo "Saved to ${DEST}"
  echo "Restart with: bash ./scripts/start-vm.sh"
  exit 0
fi

echo "Could not copy disk from container (may already be gone)." >&2
echo "Try: sudo find /var/lib/docker -name mac_hdd_ng.img -size +1G" >&2
exit 1
