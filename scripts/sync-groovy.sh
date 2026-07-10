#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

SRC="${GROOVY_SOURCE_PATH}"
DEST="${REPO_ROOT}/${GROOVY_WORKSPACE_PATH}"

if [[ ! -d "${SRC}" ]]; then
  echo "Groove source not found at: ${SRC}" >&2
  echo "Set GROOVY_SOURCE_PATH in .env (WSL path, e.g. /mnt/c/dev/groovy)." >&2
  exit 1
fi

mkdir -p "${DEST}"

echo "Syncing Groove source"
echo "  from: ${SRC}"
echo "  to:   ${DEST}"

rsync -a --delete \
  --exclude '.git/' \
  --exclude 'node_modules/' \
  --exclude 'ios/' \
  --exclude 'android/' \
  --exclude '.expo/' \
  --exclude 'dist/' \
  --exclude 'build/' \
  --exclude 'artifacts/' \
  --exclude 'Payload/' \
  --exclude '*.ipa' \
  --exclude '.DS_Store' \
  "${SRC}/" "${DEST}/"

echo "Sync complete."
