#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=artifact-naming.sh
source "${SCRIPT_DIR}/artifact-naming.sh"
load_env

"${SCRIPT_DIR}/check-host.sh"

if ! docker ps --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
  echo "macOS VM is not running. Starting it..."
  "${SCRIPT_DIR}/start-vm.sh"
else
  wait_for_ssh 30
fi

if ! ssh_guest "test -f '${GUEST_TOOLCHAIN_MARKER}' -o -f '${GUEST_HOME}/.groove-toolchain-ready' -o -f '${GUEST_HOME}/.ipabox-toolchain-ready' && xcodebuild -version >/dev/null 2>&1"; then
  echo "Guest toolchain not provisioned yet (or Xcode missing)."
  "${SCRIPT_DIR}/provision-guest.sh"
fi

"${SCRIPT_DIR}/sync-app.sh"

LOCAL_APP="${REPO_ROOT}/${APP_WORKSPACE_PATH}"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/ios"
mkdir -p "${ARTIFACTS_DIR}"

echo "=== Uploading project to macOS guest ==="
ssh_guest "mkdir -p '${GUEST_BUILD_ROOT}'"
ssh_guest "chmod -R u+w '${GUEST_BUILD_ROOT}' 2>/dev/null || true"
# Do not rm -rf the guest tree — preserve node_modules/, ios/, build/, .ipabox-cache/
rsync -a --delete \
  -e "sshpass -p '${OSX_SSH_PASS}' ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${OSX_SSH_PORT}" \
  --exclude 'node_modules/' \
  --exclude 'ios/' \
  --exclude 'build/' \
  --exclude '.ipabox-cache/' \
  --exclude '.expo/' \
  "${LOCAL_APP}/" \
  "${OSX_SSH_USER}@${OSX_SSH_HOST}:${GUEST_BUILD_ROOT}/"

scp_guest_script "${REPO_ROOT}/recipes/expo/ios.sh" "${GUEST_BUILD_ROOT}/build-ios.sh"
scp_guest_script "${SCRIPT_DIR}/guest/build-cache.sh" "${GUEST_BUILD_ROOT}/build-cache.sh"
scp_guest_script "${SCRIPT_DIR}/guest/fix-xcode-components.sh" "${GUEST_BUILD_ROOT}/fix-xcode-components.sh"
ssh_guest "chmod +x '${GUEST_BUILD_ROOT}/build-ios.sh' '${GUEST_BUILD_ROOT}/build-cache.sh' '${GUEST_BUILD_ROOT}/fix-xcode-components.sh'"

if [[ "${IPABOX_BUILD_CLEAN:-0}" == "1" ]]; then
  echo "=== Clean build requested — wiping guest cache on VM ==="
fi

echo "=== Building on macOS guest (BUILD_CACHE=${BUILD_CACHE:-1}) ==="
ssh_guest "BUILD_CACHE='${BUILD_CACHE:-1}' IPABOX_BUILD_CLEAN='${IPABOX_BUILD_CLEAN:-0}' IOS_SCHEME='${IOS_SCHEME}' IOS_WORKSPACE='${IOS_WORKSPACE}' IOS_APP_NAME='${IOS_APP_NAME}' PREBUILD_EXTRA_PATHS='${PREBUILD_EXTRA_PATHS:-}' bash '${GUEST_BUILD_ROOT}/build-ios.sh' '${GUEST_BUILD_ROOT}'"

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
GIT_SHORT="$(artifact_git_short)"
OUTPUT_BASENAME="$(artifact_filename ios "${GIT_SHORT}" "${TIMESTAMP}")"
OUTPUT_IPA="${ARTIFACTS_DIR}/${OUTPUT_BASENAME}"
GUEST_IPA="${GUEST_BUILD_ROOT}/${IOS_APP_NAME}-unsigned.ipa"

sshpass -p "${OSX_SSH_PASS}" scp \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -P "${OSX_SSH_PORT}" \
  "${OSX_SSH_USER}@${OSX_SSH_HOST}:${GUEST_IPA}" \
  "${OUTPUT_IPA}"

LATEST_MODE="$(artifact_publish_latest "${OUTPUT_IPA}" "${ARTIFACTS_DIR}" ios)"
PRUNED="$(artifact_prune_old "${ARTIFACTS_DIR}" ios)"
artifact_write_manifest "${OUTPUT_IPA}" "${ARTIFACTS_DIR}" "${GIT_SHORT}" "${TIMESTAMP}" "${LATEST_MODE}" "${PRUNED}" ios
artifact_print_summary "${OUTPUT_IPA}" "${ARTIFACTS_DIR}" "${GIT_SHORT}" "${LATEST_MODE}" "${PRUNED}" ios

# Export for ipabox build --json (read by cmd_build via manifest)
export ARTIFACT_MANIFEST="${ARTIFACTS_DIR}/$(artifact_latest_basename ios)"
export ARTIFACT_MANIFEST="${ARTIFACT_MANIFEST%.ipa}.json"
