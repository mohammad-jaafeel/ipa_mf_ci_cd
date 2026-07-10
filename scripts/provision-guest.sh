#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

wait_for_ssh 60

XCODE_XIP_PATH="${XCODE_XIP_PATH:-}"

echo "=== Provisioning macOS guest toolchain (one-time, can take hours) ==="

scp_to_guest "${SCRIPT_DIR}/guest/provision-toolchain.sh" "/Users/user/provision-toolchain.sh"
ssh_guest "chmod +x /Users/user/provision-toolchain.sh"
ssh_guest "XCODE_XIP_PATH='${XCODE_XIP_PATH}' /Users/user/provision-toolchain.sh"

echo "Guest provisioning finished."
