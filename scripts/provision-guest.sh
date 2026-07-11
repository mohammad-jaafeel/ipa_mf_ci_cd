#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

wait_for_ssh 60

XCODE_XIP_PATH="${XCODE_XIP_PATH:-}"

echo "=== Provisioning macOS guest toolchain (one-time, can take hours) ==="

if ! ssh_guest "sudo -n true" >/dev/null 2>&1; then
  cat <<EOF

One-time step required on the Mac (VNC → Terminal):

  sudo sh -c 'echo "${OSX_SSH_USER} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/ipabox && chmod 440 /etc/sudoers.d/ipabox'

Enter your Mac password when prompted, then re-run:

  ./bin/ipabox provision

This lets headless SSH run Xcode install without password prompts.
EOF
  exit 1
fi

GUEST_XIP=""
if [[ -n "${XCODE_XIP_PATH}" ]]; then
  if [[ ! -f "${XCODE_XIP_PATH}" ]]; then
    echo "XCODE_XIP_PATH not found on host: ${XCODE_XIP_PATH}" >&2
    exit 1
  fi
  GUEST_XIP="${GUEST_HOME}/Downloads/$(basename "${XCODE_XIP_PATH}")"
  ssh_guest "mkdir -p '${GUEST_HOME}/Downloads'"
  if ssh_guest "test -f '${GUEST_XIP}'"; then
    echo "Xcode .xip already on guest: ${GUEST_XIP}"
  else
    echo "Copying Xcode .xip to guest (large file — can take 30+ minutes)..."
    scp_to_guest "${XCODE_XIP_PATH}" "${GUEST_XIP}"
  fi
fi

scp_guest_script "${SCRIPT_DIR}/guest/provision-toolchain.sh" "${GUEST_HOME}/provision-toolchain.sh"
scp_guest_script "${SCRIPT_DIR}/guest/fix-xcode-components.sh" "${GUEST_HOME}/fix-xcode-components.sh"
ssh_guest "chmod +x '${GUEST_HOME}/provision-toolchain.sh' '${GUEST_HOME}/fix-xcode-components.sh'"

XIP_Q="$(printf '%q' "${GUEST_XIP}")"
ssh_guest "XCODE_XIP_PATH=${XIP_Q} bash '${GUEST_HOME}/provision-toolchain.sh'"

echo "Guest provisioning finished."
