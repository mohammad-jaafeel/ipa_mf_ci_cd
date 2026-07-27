#!/usr/bin/env bash
# Host orchestrator: sync Expo app and build Android APK on WSL (no VM).
# Builds on a Linux-native path (not /mnt/c) to avoid WSL filesystem / path bugs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
# shellcheck source=artifact-naming.sh
source "${SCRIPT_DIR}/artifact-naming.sh"
load_env
assert_user_wsl_distro

ANDROID_HOME="${ANDROID_HOME:-${HOME}/.local/share/android-sdk}"
ANDROID_TOOLCHAIN_MARKER="${ANDROID_TOOLCHAIN_MARKER:-${HOME}/.ipabox-android-ready}"
ANDROID_BUILD_ROOT="${ANDROID_BUILD_ROOT:-${HOME}/.cache/local-build-box/builds/${APP_SLUG}}"
export ANDROID_HOME
export ANDROID_SDK_ROOT="${ANDROID_HOME}"

# Prefer user-local Temurin if JAVA_HOME unset
if [[ -z "${JAVA_HOME:-}" && -x "${HOME}/.local/share/ipabox-jdk/jdk-17/bin/java" ]]; then
  export JAVA_HOME="${HOME}/.local/share/ipabox-jdk/jdk-17"
  export PATH="${JAVA_HOME}/bin:${PATH}"
fi

if [[ ! -f "${ANDROID_TOOLCHAIN_MARKER}" ]]; then
  echo "Android toolchain not provisioned. Running provision-android.sh..."
  "${SCRIPT_DIR}/provision-android.sh"
fi

if ! command -v java >/dev/null 2>&1; then
  echo "FAIL: java not found. Run: ./bin/ipabox provision android" >&2
  exit 2
fi

if [[ ! -d "${ANDROID_HOME}/platform-tools" ]]; then
  echo "FAIL: ANDROID_HOME incomplete (${ANDROID_HOME}). Run: ./bin/ipabox provision android" >&2
  exit 2
fi

for bin in rsync; do
  if ! command -v "${bin}" >/dev/null 2>&1; then
    echo "FAIL: missing dependency: ${bin}" >&2
    exit 2
  fi
done

ensure_node() {
  if command -v node >/dev/null 2>&1; then
    return 0
  fi
  export NVM_DIR="${HOME}/.nvm"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck disable=SC1090
    source "${NVM_DIR}/nvm.sh"
  fi
  if ! command -v node >/dev/null 2>&1; then
    echo "Node.js not found. Run: ./bin/ipabox provision android" >&2
    exit 2
  fi
}

ensure_node

"${SCRIPT_DIR}/sync-app.sh"

LOCAL_APP="${REPO_ROOT}/${APP_WORKSPACE_PATH}"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/android"
mkdir -p "${ARTIFACTS_DIR}" "${ANDROID_BUILD_ROOT}"

echo "=== Syncing workspace → Linux build root ==="
echo "  from: ${LOCAL_APP}"
echo "  to:   ${ANDROID_BUILD_ROOT}"
# Preserve node_modules/, android/, .ipabox-cache/ for incremental builds
rsync -a --delete \
  --exclude 'node_modules/' \
  --exclude '/android/' \
  --exclude 'build/' \
  --exclude '.ipabox-cache/' \
  --exclude '.expo/' \
  "${LOCAL_APP}/" "${ANDROID_BUILD_ROOT}/"

cp -f "${SCRIPT_DIR}/build-cache-wsl.sh" "${ANDROID_BUILD_ROOT}/build-cache-wsl.sh"
python3 -c "from pathlib import Path; p=Path('${ANDROID_BUILD_ROOT}/build-cache-wsl.sh'); p.write_bytes(p.read_bytes().replace(b'\r\n',b'\n').replace(b'\r',b'\n'))"

echo "=== Building Android APK on WSL (BUILD_CACHE=${BUILD_CACHE:-1}) ==="
BUILD_ROOT="${ANDROID_BUILD_ROOT}" \
APP_SLUG="${APP_SLUG}" \
ANDROID_HOME="${ANDROID_HOME}" \
ANDROID_VARIANT="${ANDROID_VARIANT:-release}" \
BUILD_CACHE="${BUILD_CACHE:-1}" \
IPABOX_BUILD_CLEAN="${IPABOX_BUILD_CLEAN:-0}" \
PREBUILD_EXTRA_PATHS="${PREBUILD_EXTRA_PATHS:-}" \
NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=8192}" \
  bash "${REPO_ROOT}/recipes/expo/android.sh" "${ANDROID_BUILD_ROOT}"

STAGED_APK="${ANDROID_BUILD_ROOT}/${APP_SLUG}-unsigned.apk"
if [[ ! -f "${STAGED_APK}" ]]; then
  echo "FAIL: expected APK at ${STAGED_APK}" >&2
  exit 4
fi

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
GIT_SHORT="$(artifact_git_short)"
OUTPUT_BASENAME="$(artifact_filename android "${GIT_SHORT}" "${TIMESTAMP}")"
OUTPUT_APK="${ARTIFACTS_DIR}/${OUTPUT_BASENAME}"

cp -f "${STAGED_APK}" "${OUTPUT_APK}"

LATEST_MODE="$(artifact_publish_latest "${OUTPUT_APK}" "${ARTIFACTS_DIR}" android)"
PRUNED="$(artifact_prune_old "${ARTIFACTS_DIR}" android)"
artifact_write_manifest "${OUTPUT_APK}" "${ARTIFACTS_DIR}" "${GIT_SHORT}" "${TIMESTAMP}" "${LATEST_MODE}" "${PRUNED}" android
artifact_print_summary "${OUTPUT_APK}" "${ARTIFACTS_DIR}" "${GIT_SHORT}" "${LATEST_MODE}" "${PRUNED}" android

export ARTIFACT_MANIFEST="${ARTIFACTS_DIR}/$(artifact_latest_basename android)"
export ARTIFACT_MANIFEST="${ARTIFACT_MANIFEST%.apk}.json"
