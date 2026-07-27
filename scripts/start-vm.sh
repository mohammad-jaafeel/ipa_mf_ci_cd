#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

"${SCRIPT_DIR}/check-host.sh"

mkdir -p "${OSX_STORAGE_PATH}"
touch "${OSX_STORAGE_PATH}/osx.env"
if [[ ! -f "${OSX_DISK_IMAGE}" ]] || [[ "$(stat -c '%s' "${OSX_DISK_IMAGE}" 2>/dev/null || echo 0)" -lt 1048576 ]]; then
  if command -v qemu-img >/dev/null 2>&1; then
    qemu-img create -f qcow2 "${OSX_DISK_IMAGE}" 80G
  else
    touch "${OSX_DISK_IMAGE}"
  fi
fi

cd "${REPO_ROOT}/docker"

compose_args=(--env-file "${REPO_ROOT}/.env" -f docker-compose.yml)
if has_kvm; then
  compose_args+=(-f docker-compose.kvm.yml)
  echo "Starting docker-osx with KVM acceleration..."
else
  echo "Starting docker-osx without KVM (software emulation — first boot can take 1-3+ hours)..."
fi

echo "VM disk storage: ${OSX_STORAGE_PATH}"
echo "VM disk image:   ${OSX_DISK_IMAGE:-${OSX_STORAGE_PATH}/mac_hdd_ng.img}"

export OSX_STORAGE_PATH
export OSX_DISK_IMAGE

# Avoid forced :latest pulls that re-download BaseSystem on every start.
# Set IPABOX_PULL_OSX=1 to refresh the docker-osx image explicitly.
if [[ "${IPABOX_PULL_OSX:-0}" == "1" ]]; then
  docker compose "${compose_args[@]}" pull
fi
docker compose "${compose_args[@]}" up -d

echo ""
echo "Container started. macOS install can take a long time on first boot."
echo "Monitor: docker logs -f ${DOCKER_OSX_CONTAINER:-docker-osx-local-build-box}"
echo "Wait for SSH: bash ./scripts/wait-ssh.sh"
echo ""

if wait_for_ssh 12; then
  echo "SSH is already up."
else
  echo "SSH not ready yet (expected on first boot). Run:"
  echo "  bash ./scripts/wait-ssh.sh"
fi
