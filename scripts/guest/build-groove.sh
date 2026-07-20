#!/usr/bin/env bash
# Deprecated: use recipes/expo/ios.sh. Thin wrapper for external callers.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
# When copied to the guest, the recipe lives beside this script as build-ios.sh.
if [[ -f "${SCRIPT_DIR}/build-ios.sh" ]]; then
  exec bash "${SCRIPT_DIR}/build-ios.sh" "$@"
fi
exec bash "${REPO_ROOT}/recipes/expo/ios.sh" "$@"
