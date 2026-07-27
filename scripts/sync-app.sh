#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

SRC="${APP_SOURCE_PATH}"
DEST="${REPO_ROOT}/${APP_WORKSPACE_PATH}"

if [[ ! -d "${SRC}" ]]; then
  echo "Expo app source not found at: ${SRC}" >&2
  echo "Set APP_SOURCE_PATH in .env (WSL path, e.g. /mnt/c/dev/my-app)." >&2
  exit 1
fi

mkdir -p "${DEST}"

echo "Syncing app source"
echo "  from: ${SRC}"
echo "  to:   ${DEST}"

# Leading slash on android/ios = transfer-root only, so local Expo modules
# under modules/*/android are preserved for autolinking.
rsync -a --delete \
  --exclude '.git/' \
  --exclude 'node_modules/' \
  --exclude '/ios/' \
  --exclude '/android/' \
  --exclude '.expo/' \
  --exclude 'dist/' \
  --exclude 'build/' \
  --exclude 'releases/' \
  --exclude 'Payload/' \
  --exclude '*.ipa' \
  --exclude '*.apk' \
  --exclude '.DS_Store' \
  "${SRC}/" "${DEST}/"

echo "Sync complete."
