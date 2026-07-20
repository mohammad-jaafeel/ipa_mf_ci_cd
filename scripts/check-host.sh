#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env
assert_user_wsl_distro

echo "=== Host readiness check (WSL / Linux) ==="

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "WARN: Not running inside WSL. These scripts are tuned for WSL2 on Windows 11."
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "FAIL: docker not found. Run scripts/install-docker.ps1 from Windows, then reopen WSL."
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "FAIL: Docker daemon is not reachable from WSL."
  echo "     Enable WSL integration in Docker Desktop -> Settings -> Resources -> WSL Integration."
  exit 1
fi

for bin in sshpass rsync zip; do
  if ! command -v "${bin}" >/dev/null 2>&1; then
    echo "FAIL: missing dependency: ${bin}"
    echo "     Run: scripts/setup-host.sh"
    exit 1
  fi
done

mkdir -p "${REPO_ROOT}/docker/storage" "${REPO_ROOT}/workspace" "${REPO_ROOT}/artifacts"

if has_kvm; then
  echo "OK: /dev/kvm is available (hardware acceleration)."
elif kvm_needs_group; then
  echo "WARN: /dev/kvm exists but your user cannot access it."
  echo "      Fix: sudo usermod -aG kvm \"\$USER\" && wsl --shutdown"
  echo "      Then reopen Ubuntu and run: groups   # should list kvm"
else
  echo "WARN: /dev/kvm not available. Builds will use software CPU emulation and run much slower."
  echo "      On Windows 11, try: wsl --shutdown, enable Virtual Machine Platform, reboot."
fi

free_gb="$(df -BG "${REPO_ROOT}" | awk 'NR==2 {gsub(/G/,"",$4); print $4}')"
if [[ "${free_gb}" -lt 64 ]]; then
  echo "WARN: Less than 64 GB free on the repo filesystem (${free_gb} GB). VM + Xcode need ~80 GB."
else
  echo "OK: Filesystem free space ${free_gb} GB."
fi

echo "Host check complete."

# Optional Android toolchain status (informational — does not fail doctor)
if command -v java >/dev/null 2>&1; then
  echo "OK: java available ($(java -version 2>&1 | head -n 1))"
else
  echo "INFO: java not found (needed for Android). Run: ./bin/ipabox provision android"
fi
if [[ -n "${ANDROID_HOME:-}" && -d "${ANDROID_HOME}/platform-tools" ]]; then
  echo "OK: Android SDK at ${ANDROID_HOME}"
elif [[ -f "${HOME}/.ipabox-android-ready" ]]; then
  echo "WARN: Android marker present but platform-tools missing under ANDROID_HOME=${ANDROID_HOME:-unset}"
else
  echo "INFO: Android SDK not provisioned yet. Run: ./bin/ipabox provision android"
fi
