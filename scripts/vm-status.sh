#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

echo "=== macOS VM live status ==="

if ! docker ps --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
  echo "Container is NOT running."
  echo "Start with: bash ./scripts/start-vm.sh"
  exit 1
fi

echo "Container: running"
docker stats "${DOCKER_OSX_CONTAINER}" --no-stream --format 'CPU: {{.CPUPerc}}  MEM: {{.MemUsage}}  PIDS: {{.PIDs}}'

if docker top "${DOCKER_OSX_CONTAINER}" 2>/dev/null | grep -q qemu-system-x86_64; then
  echo "QEMU: running (high CPU during install is normal)"
else
  echo "QEMU: not seen in process list yet"
fi

echo ""
if sshpass -p "${OSX_SSH_PASS}" ssh \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=3 \
  -p "${OSX_SSH_PORT}" \
  "${OSX_SSH_USER}@${OSX_SSH_HOST}" \
  "echo ready" >/dev/null 2>&1; then
  echo "SSH: READY"
else
  echo "SSH: not ready yet (macOS still installing — can take hours without KVM)"
fi

echo ""
echo "View macOS screen: VNC -> localhost:5999"
echo "Watch logs (may look stuck after ALSA lines): docker logs --tail 20 ${DOCKER_OSX_CONTAINER:-docker-osx-local-build-box}"
