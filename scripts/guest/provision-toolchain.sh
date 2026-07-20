#!/usr/bin/env bash
set -euo pipefail

# Executed on the macOS guest over SSH from provision-guest.sh.
# Requires one-time passwordless sudo (see provision-guest.sh preflight).

guest_sudo() {
  sudo "$@"
}

require_cmd() {
  local name="$1"
  if ! command -v "${name}" >/dev/null 2>&1; then
    echo "Missing required command: ${name}" >&2
    exit 1
  fi
}

developer_tools_ready() {
  xcode-select -p >/dev/null 2>&1 && xcrun --find clang >/dev/null 2>&1
}

install_clt_headless() {
  echo "Trying headless Command Line Tools install (softwareupdate)..."
  touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  local label
  label="$(
    softwareupdate -l 2>/dev/null \
      | grep -E '\*.*Command Line (Tools|Developer)' \
      | head -n 1 \
      | sed -E 's/^[[:space:]]*\*[[:space:]]*//'
  )"
  if [[ -z "${label}" ]]; then
    return 1
  fi
  echo "Installing: ${label}"
  guest_sudo softwareupdate -i "${label}" --agree-to-license
}

select_xcode_app() {
  local app
  if [[ -d /Applications/Xcode.app ]]; then
    app="/Applications/Xcode.app"
  else
    app="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -n 1 || true)"
  fi
  if [[ -z "${app}" || ! -d "${app}" ]]; then
    echo "Xcode.app not found in /Applications after install." >&2
    return 1
  fi
  guest_sudo xcode-select -s "${app}/Contents/Developer"
}

install_nvm() {
  export NVM_DIR="${HOME}/.nvm"
  if [[ ! -s "${NVM_DIR}/nvm.sh" ]]; then
    echo "Installing nvm..."
    rm -rf "${NVM_DIR}"
    git clone https://github.com/nvm-sh/nvm.git "${NVM_DIR}" --branch v0.40.3 --depth 1
  fi
  if [[ ! -s "${NVM_DIR}/nvm.sh" ]]; then
    echo "nvm install failed — nvm.sh missing at ${NVM_DIR}/nvm.sh" >&2
    exit 1
  fi
  # shellcheck disable=SC1090
  source "${NVM_DIR}/nvm.sh"
  nvm install 20
  nvm alias default 20
  nvm use default
}

ensure_homebrew() {
  if [[ -f /opt/homebrew/bin/brew ]]; then
    # shellcheck disable=SC1091
    eval "$(/opt/homebrew/bin/brew shellenv)"
    return
  fi
  if [[ -f /usr/local/bin/brew ]]; then
    # shellcheck disable=SC1091
    eval "$(/usr/local/bin/brew shellenv)"
    return
  fi
  echo "Installing Homebrew (needed for CocoaPods — system Ruby is too old for gem install)..."
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  if [[ -f /opt/homebrew/bin/brew ]]; then
    # shellcheck disable=SC1091
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -f /usr/local/bin/brew ]]; then
    # shellcheck disable=SC1091
    eval "$(/usr/local/bin/brew shellenv)"
  else
    echo "Homebrew install failed." >&2
    exit 1
  fi
}

install_cocoapods() {
  ensure_homebrew
  if ! command -v pod >/dev/null 2>&1; then
    brew install cocoapods
  fi
}

configure_guest_locale() {
  export LANG=en_US.UTF-8
  export LC_ALL=en_US.UTF-8
  export LANGUAGE=en_US.UTF-8
  for rc in "${HOME}/.profile" "${HOME}/.zshrc" "${HOME}/.bash_profile"; do
    if [[ -f "${rc}" ]] && ! grep -q 'LANG=en_US.UTF-8' "${rc}" 2>/dev/null; then
      printf '\nexport LANG=en_US.UTF-8\nexport LC_ALL=en_US.UTF-8\n' >>"${rc}"
    fi
  done
  if [[ ! -f "${HOME}/.profile" ]]; then
    printf 'export LANG=en_US.UTF-8\nexport LC_ALL=en_US.UTF-8\n' >"${HOME}/.profile"
  fi
}

configure_xcode() {
  select_xcode_app || true
  guest_sudo xcodebuild -license accept || true
  xcode-select -p
  xcodebuild -version
  if [[ -f "${HOME}/fix-xcode-components.sh" ]]; then
    bash "${HOME}/fix-xcode-components.sh"
  fi
}

vnc_clt_instructions() {
  cat >&2 <<'MSG'

Developer tools are not ready yet.

On the Mac (VNC → Terminal), run:
  xcode-select --install

Click **Install** in the popup and wait until it finishes (10–20 minutes),
then re-run from WSL:
  ./bin/ipabox provision
MSG
}

echo "=== Guest: sudo access ==="
if ! sudo -n true 2>/dev/null; then
  echo "Passwordless sudo not configured. Run the one-time VNC step, then re-run ./bin/ipabox provision" >&2
  exit 1
fi
echo "sudo OK"

echo "=== Guest: base tools ==="
require_cmd git
require_cmd rsync
require_cmd xip

echo "=== Guest: Xcode ==="
if ! xcodebuild -version >/dev/null 2>&1; then
  if [[ -z "${XCODE_XIP_PATH:-}" || ! -f "${XCODE_XIP_PATH}" ]]; then
    cat <<'MSG'
Xcode is not installed and XCODE_XIP_PATH was not provided on the guest.

Set XCODE_XIP_PATH in .env (WSL path to the .xip on Windows), then re-run:
  ./bin/ipabox provision
MSG
    exit 1
  fi

  XIP_DIR="$(cd "$(dirname "${XCODE_XIP_PATH}")" && pwd)"
  XIP_FILE="$(basename "${XCODE_XIP_PATH}")"
  XCODE_APP="${XIP_DIR}/Xcode.app"

  if [[ ! -d "${XCODE_APP}" ]]; then
    echo "Expanding ${XCODE_XIP_PATH} (this takes a long time)..."
    cd "${XIP_DIR}"
    xip -x "${XIP_FILE}"
  fi

  if [[ ! -d /Applications/Xcode.app ]]; then
    echo "Moving Xcode.app to /Applications..."
    guest_sudo mv "${XCODE_APP}" /Applications/Xcode.app
  fi

  select_xcode_app
fi

configure_xcode

if ! developer_tools_ready; then
  install_clt_headless || true
fi

if ! developer_tools_ready; then
  vnc_clt_instructions
  exit 1
fi

echo "=== Guest: Node.js 20 via nvm ==="
install_nvm

echo "=== Guest: CocoaPods ==="
install_cocoapods
configure_guest_locale

export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
node --version
pod --version

mkdir -p "${GUEST_BUILD_ROOT:-${HOME}/builds/groove}"
touch "${HOME}/.ipabox-toolchain-ready"
touch "${HOME}/.groove-toolchain-ready"
echo "Toolchain ready."
