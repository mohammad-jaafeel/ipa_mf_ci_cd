#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

"${SCRIPT_DIR}/check-host.sh"

if ! docker ps --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
  echo "macOS VM is not running. Starting it..."
  "${SCRIPT_DIR}/start-vm.sh"
else
  wait_for_ssh 30
fi

if ! ssh_guest "test -f '${GUEST_TOOLCHAIN_MARKER}' && xcodebuild -version >/dev/null 2>&1"; then
  echo "Guest toolchain not provisioned yet (or Xcode missing)."
  "${SCRIPT_DIR}/provision-guest.sh"
fi

"${SCRIPT_DIR}/sync-groovy.sh"

LOCAL_APP="${REPO_ROOT}/${GROOVY_WORKSPACE_PATH}"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts"
mkdir -p "${ARTIFACTS_DIR}"

echo "=== Uploading project to macOS guest ==="
ssh_guest "chmod -R u+w '${GUEST_BUILD_ROOT}' 2>/dev/null || true"
ssh_guest "rm -rf '${GUEST_BUILD_ROOT}' 2>/dev/null || sudo rm -rf '${GUEST_BUILD_ROOT}'"
ssh_guest "mkdir -p '${GUEST_BUILD_ROOT}'"
rsync -a --delete \
  -e "sshpass -p '${OSX_SSH_PASS}' ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${OSX_SSH_PORT}" \
  --exclude 'node_modules/' \
  --exclude 'ios/' \
  --exclude '.expo/' \
  "${LOCAL_APP}/" \
  "${OSX_SSH_USER}@${OSX_SSH_HOST}:${GUEST_BUILD_ROOT}/"

scp_guest_script "${SCRIPT_DIR}/guest/build-groove.sh" "${GUEST_BUILD_ROOT}/build-groove.sh"
scp_guest_script "${SCRIPT_DIR}/guest/fix-xcode-components.sh" "${GUEST_BUILD_ROOT}/fix-xcode-components.sh"
ssh_guest "chmod +x '${GUEST_BUILD_ROOT}/build-groove.sh' '${GUEST_BUILD_ROOT}/fix-xcode-components.sh'"

echo "=== Building on macOS guest ==="
ssh_guest "bash '${GUEST_BUILD_ROOT}/build-groove.sh' '${GUEST_BUILD_ROOT}'"

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OUTPUT_IPA="${ARTIFACTS_DIR}/groove-unsigned-${TIMESTAMP}.ipa"

sshpass -p "${OSX_SSH_PASS}" scp \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -P "${OSX_SSH_PORT}" \
  "${OSX_SSH_USER}@${OSX_SSH_HOST}:${GUEST_BUILD_ROOT}/groove-unsigned.ipa" \
  "${OUTPUT_IPA}"

ln -sfn "$(basename "${OUTPUT_IPA}")" "${ARTIFACTS_DIR}/groove-unsigned-latest.ipa"

echo ""
echo "Build complete."
echo "  IPA: ${OUTPUT_IPA}"
echo "  Latest symlink: ${ARTIFACTS_DIR}/groove-unsigned-latest.ipa"
echo ""
echo "Sideload with Sideloadly or your existing workflow."
