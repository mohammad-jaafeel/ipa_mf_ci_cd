#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

echo "=== macOS VM diagnostics ==="

if docker ps -a --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
  docker inspect "${DOCKER_OSX_CONTAINER}" --format \
    'Container: {{.Name}}
Status: {{.State.Status}}
RestartCount: {{.RestartCount}}
OOMKilled: {{.State.OOMKilled}}
StartedAt: {{.State.StartedAt}}'
else
  echo "Container ${DOCKER_OSX_CONTAINER} not found."
fi

echo ""
if has_kvm; then
  echo "KVM: available"
else
  echo "KVM: NOT available (software emulation — very slow first boot)"
fi

echo ""
echo "WSL memory:"
free -h | head -2

echo ""
echo "Configured guest RAM: ${OSX_RAM} GB, cores: ${OSX_CORES}"
echo "VM storage path: ${OSX_STORAGE_PATH}"
echo "VM disk image:   ${OSX_DISK_IMAGE:-${OSX_STORAGE_PATH}/mac_hdd_ng.img}"
if [[ -f "${OSX_DISK_IMAGE:-${OSX_STORAGE_PATH}/mac_hdd_ng.img}" ]]; then
  ls -lh "${OSX_DISK_IMAGE:-${OSX_STORAGE_PATH}/mac_hdd_ng.img}" 2>/dev/null || true
elif [[ -d "${OSX_STORAGE_PATH}" ]]; then
  du -sh "${OSX_STORAGE_PATH}" 2>/dev/null || true
  ls -lah "${OSX_STORAGE_PATH}" 2>/dev/null | head -20
else
  echo "Storage directory does not exist yet."
fi

echo ""
if ss -tln 2>/dev/null | grep -q ":${OSX_SSH_PORT} "; then
  echo "Port ${OSX_SSH_PORT}: listening"
else
  echo "Port ${OSX_SSH_PORT}: not listening"
fi

echo ""
echo "Recent log lines:"
docker logs --tail 25 "${DOCKER_OSX_CONTAINER}" 2>&1 || true

echo ""
echo "If RestartCount is high, reset and use Linux-native storage + lower RAM:"
echo "  docker compose -f docker/docker-compose.yml down"
echo "  rm -rf \"${OSX_STORAGE_PATH}\"/*"
echo "  # set in .env: OSX_RAM=4, OSX_CORES=2"
echo "  bash ./scripts/start-vm.sh"
echo "  bash ./scripts/wait-ssh.sh"
