#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
assert_user_wsl_distro

echo "=== Installing WSL host dependencies ==="

if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y \
    ca-certificates \
    curl \
    git \
    rsync \
    sshpass \
    zip \
    unzip

  if kvm_device_exists && ! id -nG | grep -qw kvm; then
    echo "Adding user to kvm group for /dev/kvm access..."
    sudo usermod -aG kvm "${USER}"
    echo "Added ${USER} to group kvm. Run: wsl --shutdown  (then reopen Ubuntu)"
  fi
else
  echo "Unsupported distro. Install manually: rsync sshpass zip unzip curl git"
  exit 1
fi

mkdir -p "${REPO_ROOT}/docker/storage" "${REPO_ROOT}/workspace" "${REPO_ROOT}/artifacts"

if [[ ! -f "${REPO_ROOT}/.env" ]]; then
  sed 's/\r$//' "${REPO_ROOT}/.env.example" > "${REPO_ROOT}/.env"
  # Default VM storage to WSL home (ext4), not /mnt/c.
  storage_path="${HOME}/.local/share/local-build-box/vm-storage"
  if ! grep -q '^OSX_STORAGE_PATH=' "${REPO_ROOT}/.env"; then
    echo "OSX_STORAGE_PATH=${storage_path}" >> "${REPO_ROOT}/.env"
  fi
  echo "Created .env from .env.example"
else
  sed -i 's/\r$//' "${REPO_ROOT}/.env"
fi

"${SCRIPT_DIR}/check-host.sh"

echo ""
echo "Add ipabox to your PATH (optional):"
echo "  echo 'export PATH=\"${REPO_ROOT}/bin:\$PATH\"' >> ~/.bashrc"
echo ""
echo "Then:"
echo "  ipabox doctor"
echo "  ipabox box start"
