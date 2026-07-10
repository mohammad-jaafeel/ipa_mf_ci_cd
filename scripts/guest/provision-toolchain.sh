#!/usr/bin/env bash
set -euo pipefail

# Executed on the macOS guest (stdin over SSH from provision-guest.sh).

export DEBIAN_FRONTEND=noninteractive

echo "=== Guest: base packages ==="
if ! command -v brew >/dev/null 2>&1; then
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

if [[ -f /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -f /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

brew update
brew install cocoapods git rsync

echo "=== Guest: Node.js 20 via nvm ==="
export NVM_DIR="${HOME}/.nvm"
if [[ ! -d "${NVM_DIR}" ]]; then
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
fi
# shellcheck disable=SC1090
source "${NVM_DIR}/nvm.sh"
nvm install 20
nvm alias default 20

echo "=== Guest: Xcode ==="
if ! xcodebuild -version >/dev/null 2>&1; then
  if [[ -n "${XCODE_XIP_PATH:-}" && -f "${XCODE_XIP_PATH}" ]]; then
    echo "Installing Xcode from XCODE_XIP_PATH=${XCODE_XIP_PATH}"
    brew install xcodesorg/made/xcodes
    xcodes install "$(basename "${XCODE_XIP_PATH}" .xip)" --path "${XCODE_XIP_PATH}" --experimental-unxip
    XCODE_APP="$(ls -d /Applications/Xcode*.app | head -n 1)"
    xcodes select "${XCODE_APP}"
  else
    cat <<'MSG'
Xcode is not installed and XCODE_XIP_PATH was not provided.

Download a Xcode .xip with a free Apple ID (developer.apple.com/download),
copy it into WSL, set XCODE_XIP_PATH in .env, then re-run provision-guest.sh.

Example:
  XCODE_XIP_PATH=/mnt/c/Users/you/Downloads/Xcode_16.2.xip

MSG
    exit 1
  fi
fi

sudo xcodebuild -license accept || true
xcodebuild -runFirstLaunch || true
xcode-select -p
xcodebuild -version
node --version
pod --version

mkdir -p /Users/user/builds/groove
touch /Users/user/.groove-toolchain-ready
echo "Toolchain ready."
