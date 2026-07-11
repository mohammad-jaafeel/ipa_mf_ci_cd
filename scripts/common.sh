#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${BASH_VERSION:-}" ]]; then
  echo "This script requires bash. Run: bash $0" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_user_wsl_distro() {
  local distro="${WSL_DISTRO_NAME:-$(hostname 2>/dev/null || true)}"

  if [[ "${distro}" == "docker-desktop" ]] || [[ "${distro}" == "docker-desktop-data" ]]; then
    cat >&2 <<'EOF'
FAIL: You are in Docker Desktop's internal WSL distro.

That environment cannot run this build system. Use your Ubuntu (or Debian) WSL distro:

  exit
  wsl -l -v
  wsl -d Ubuntu
  cd /mnt/c/dev/local-build-box
  bash ./scripts/setup-host.sh

If Ubuntu is not listed, install it from PowerShell:
  wsl --install -d Ubuntu
EOF
    exit 1
  fi
}

resolve_storage_path() {
  local new_path="${HOME}/.local/share/local-build-box/vm-storage"
  local old_path="${HOME}/.local/share/ipa_mf_ci_cd/vm-storage"

  if [[ -n "${OSX_STORAGE_PATH:-}" ]]; then
    echo "${OSX_STORAGE_PATH}"
    return
  fi

  if [[ -f "${old_path}/mac_hdd_ng.img" ]]; then
    echo "${old_path}"
    return
  fi

  echo "${new_path}"
}

resolve_docker_container() {
  if [[ -n "${DOCKER_OSX_CONTAINER:-}" ]]; then
    echo "${DOCKER_OSX_CONTAINER}"
    return
  fi

  if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q '^docker-osx-groove$'; then
    echo "docker-osx-groove"
    return
  fi

  echo "docker-osx-local-build-box"
}

load_env() {
  if [[ -f "${REPO_ROOT}/.env" ]]; then
    local env_file
    env_file="$(mktemp)"
    sed 's/\r$//' "${REPO_ROOT}/.env" > "${env_file}"
    # shellcheck disable=SC1090
    source "${env_file}"
    rm -f "${env_file}"
  fi

  GROOVY_SOURCE_PATH="${GROOVY_SOURCE_PATH:-/mnt/c/dev/groovy}"
  GROOVY_WORKSPACE_PATH="${GROOVY_WORKSPACE_PATH:-workspace/groovy}"
  OSX_SSH_HOST="${OSX_SSH_HOST:-127.0.0.1}"
  OSX_SSH_PORT="${OSX_SSH_PORT:-50922}"
  OSX_SSH_USER="${OSX_SSH_USER:-user}"
  OSX_SSH_PASS="${OSX_SSH_PASS:-alpine}"
  OSX_RAM="${OSX_RAM:-4}"
  OSX_CORES="${OSX_CORES:-2}"
  OSX_STORAGE_PATH="$(resolve_storage_path)"
  OSX_DISK_IMAGE="${OSX_DISK_IMAGE:-${OSX_STORAGE_PATH}/mac_hdd_ng.img}"
  GUEST_HOME="/Users/${OSX_SSH_USER}"
  GUEST_BUILD_ROOT="${GUEST_BUILD_ROOT:-${GUEST_HOME}/builds/groove}"
  GUEST_TOOLCHAIN_MARKER="${GUEST_TOOLCHAIN_MARKER:-${GUEST_HOME}/.groove-toolchain-ready}"
  DOCKER_OSX_CONTAINER="$(resolve_docker_container)"
  COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-local-build-box}"
}

wsl_repo_path() {
  if grep -qi microsoft /proc/version 2>/dev/null; then
    echo "${REPO_ROOT}"
    return
  fi

  if command -v wslpath >/dev/null 2>&1; then
    wslpath -a "${REPO_ROOT}"
    return
  fi

  echo "${REPO_ROOT}"
}

has_kvm() {
  [[ -e /dev/kvm ]] && [[ -r /dev/kvm ]] && [[ -w /dev/kvm ]]
}

kvm_device_exists() {
  [[ -e /dev/kvm ]]
}

kvm_needs_group() {
  kvm_device_exists && ! has_kvm
}

ssh_guest() {
  local cmd="$1"
  sshpass -p "${OSX_SSH_PASS}" ssh \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=10 \
    -p "${OSX_SSH_PORT}" \
    "${OSX_SSH_USER}@${OSX_SSH_HOST}" \
    "${cmd}"
}

scp_to_guest() {
  local src="$1"
  local dest="$2"
  sshpass -p "${OSX_SSH_PASS}" scp \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -P "${OSX_SSH_PORT}" \
    -r "${src}" \
    "${OSX_SSH_USER}@${OSX_SSH_HOST}:${dest}"
}

# Copy a shell script to the guest with LF line endings (Windows CRLF breaks bash).
scp_guest_script() {
  local src="$1"
  local dest="$2"
  local tmp
  tmp="$(mktemp)"
  sed 's/\r$//' "${src}" > "${tmp}"
  scp_to_guest "${tmp}" "${dest}"
  rm -f "${tmp}"
}

wait_for_ssh() {
  local attempts="${1:-120}"
  local i

  echo "Waiting for macOS guest SSH on ${OSX_SSH_HOST}:${OSX_SSH_PORT}..."
  for ((i = 1; i <= attempts; i++)); do
    if sshpass -p "${OSX_SSH_PASS}" ssh \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o ConnectTimeout=5 \
      -p "${OSX_SSH_PORT}" \
      "${OSX_SSH_USER}@${OSX_SSH_HOST}" \
      "echo ready" >/dev/null 2>&1; then
      echo "SSH is up."
      return 0
    fi

    if (( i % 6 == 0 )); then
      local cpu="?"
      if docker ps --format '{{.Names}}' | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
        cpu="$(docker stats "${DOCKER_OSX_CONTAINER}" --no-stream --format '{{.CPUPerc}}' 2>/dev/null || echo '?')"
        echo "Still waiting... (${i}/${attempts}) QEMU container CPU: ${cpu} — logs may not change while macOS installs."
      else
        echo "Still waiting... (${i}/${attempts}) WARNING: container is not running. Run: bash ./scripts/diagnose-vm.sh"
      fi
    fi

    sleep 10
  done

  echo "Timed out waiting for macOS guest SSH." >&2
  return 1
}
