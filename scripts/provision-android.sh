#!/usr/bin/env bash
# Provision JDK 17 + Android SDK cmdline-tools on WSL (idempotent).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env
assert_user_wsl_distro

ANDROID_HOME="${ANDROID_HOME:-${HOME}/.local/share/android-sdk}"
ANDROID_TOOLCHAIN_MARKER="${ANDROID_TOOLCHAIN_MARKER:-${HOME}/.ipabox-android-ready}"
CMDLINE_VERSION="${ANDROID_CMDLINE_TOOLS_VERSION:-11076708}"
# Packages for Expo SDK 54 / modern RN
SDK_PACKAGES=(
  "platform-tools"
  "build-tools;35.0.0"
  "platforms;android-35"
)

echo "=== Android toolchain provision (WSL) ==="
echo "ANDROID_HOME=${ANDROID_HOME}"
echo "Expect ~2–4 GB disk for SDK packages."

install_jdk() {
  local local_jdk="${HOME}/.local/share/ipabox-jdk/jdk-17"
  if [[ -x "${local_jdk}/bin/java" ]]; then
    export JAVA_HOME="${local_jdk}"
    export PATH="${JAVA_HOME}/bin:${PATH}"
    echo "Java present (user-local): $("${JAVA_HOME}/bin/java" -version 2>&1 | head -n 1)"
    return 0
  fi

  if command -v java >/dev/null 2>&1; then
    local ver
    ver="$(java -version 2>&1 | head -n 1 || true)"
    echo "Java present: ${ver}"
    if java -version 2>&1 | grep -qE '"1[7-9]\.|"[2-9][0-9]\.'; then
      return 0
    fi
    echo "WARN: Java found but may not be 17+. Prefer JDK 17."
  fi

  # Prefer user-local Temurin JDK 17 (no sudo).
  echo "Installing user-local Eclipse Temurin JDK 17 (no sudo)..."
  local zip tmp api_url archive_url
  zip="$(mktemp --suffix=.tar.gz)"
  tmp="$(mktemp -d)"
  api_url="https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse?project=jdk"

  if ! command -v curl >/dev/null 2>&1; then
    echo "FAIL: curl required to download JDK." >&2
    exit 2
  fi
  if ! command -v tar >/dev/null 2>&1; then
    echo "FAIL: tar required to extract JDK." >&2
    exit 2
  fi

  if ! curl -fsSL -L -o "${zip}" "${api_url}"; then
    echo "FAIL: could not download Temurin JDK 17 from Adoptium." >&2
    rm -f "${zip}"
    rm -rf "${tmp}"
    exit 2
  fi

  tar -xzf "${zip}" -C "${tmp}"
  mkdir -p "$(dirname "${local_jdk}")"
  rm -rf "${local_jdk}"
  # Extracted dir is like jdk-17.0.x+y
  local extracted
  extracted="$(find "${tmp}" -maxdepth 1 -type d -name 'jdk-17*' | head -n 1)"
  if [[ -z "${extracted}" ]]; then
    echo "FAIL: JDK archive layout unexpected." >&2
    rm -f "${zip}"
    rm -rf "${tmp}"
    exit 2
  fi
  mv "${extracted}" "${local_jdk}"
  rm -f "${zip}"
  rm -rf "${tmp}"

  export JAVA_HOME="${local_jdk}"
  export PATH="${JAVA_HOME}/bin:${PATH}"
  echo "JAVA_HOME=${JAVA_HOME}"
  "${JAVA_HOME}/bin/java" -version
}

resolve_java_home() {
  local local_jdk="${HOME}/.local/share/ipabox-jdk/jdk-17"
  if [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]]; then
    export PATH="${JAVA_HOME}/bin:${PATH}"
    echo "JAVA_HOME=${JAVA_HOME}"
    return 0
  fi
  if [[ -x "${local_jdk}/bin/java" ]]; then
    export JAVA_HOME="${local_jdk}"
    export PATH="${JAVA_HOME}/bin:${PATH}"
    echo "JAVA_HOME=${JAVA_HOME}"
    return 0
  fi
  if [[ -d /usr/lib/jvm/java-17-openjdk-amd64 ]]; then
    export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
    export PATH="${JAVA_HOME}/bin:${PATH}"
  elif command -v javac >/dev/null 2>&1; then
    local java_bin
    java_bin="$(readlink -f "$(command -v javac)")"
    export JAVA_HOME="$(dirname "$(dirname "${java_bin}")")"
    export PATH="${JAVA_HOME}/bin:${PATH}"
  fi
  if [[ -z "${JAVA_HOME:-}" ]]; then
    echo "WARN: JAVA_HOME not set; Gradle may still find java on PATH."
  else
    echo "JAVA_HOME=${JAVA_HOME}"
  fi
}

install_cmdline_tools() {
  local base="${ANDROID_HOME}/cmdline-tools"
  local latest="${base}/latest"
  local sdkmanager="${latest}/bin/sdkmanager"

  mkdir -p "${ANDROID_HOME}"

  if [[ -x "${sdkmanager}" ]]; then
    echo "cmdline-tools already installed."
    return 0
  fi

  echo "Downloading Android cmdline-tools (${CMDLINE_VERSION})..."
  local zip tmp
  zip="$(mktemp --suffix=.zip)"
  tmp="$(mktemp -d)"
  local url="https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_VERSION}_latest.zip"

  if ! curl -fsSL -o "${zip}" "${url}"; then
    echo "FAIL: download failed: ${url}" >&2
    rm -f "${zip}"
    rm -rf "${tmp}"
    exit 2
  fi

  if command -v unzip >/dev/null 2>&1; then
    unzip -q "${zip}" -d "${tmp}"
  else
    python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "${zip}" "${tmp}"
  fi
  mkdir -p "${base}"
  rm -rf "${latest}"
  # Zip contains cmdline-tools/ — move into cmdline-tools/latest/
  if [[ -d "${tmp}/cmdline-tools" ]]; then
    mv "${tmp}/cmdline-tools" "${latest}"
  else
    mkdir -p "${latest}"
    mv "${tmp}"/* "${latest}/" 2>/dev/null || true
  fi
  rm -f "${zip}"
  rm -rf "${tmp}"

  if [[ ! -x "${latest}/bin/sdkmanager" ]]; then
    echo "FAIL: sdkmanager missing after extract." >&2
    exit 2
  fi
  echo "cmdline-tools installed at ${latest}"
}

accept_licenses_and_install() {
  local sdkmanager="${ANDROID_HOME}/cmdline-tools/latest/bin/sdkmanager"
  export ANDROID_HOME
  export ANDROID_SDK_ROOT="${ANDROID_HOME}"

  echo "Accepting SDK licenses..."
  yes | "${sdkmanager}" --sdk_root="${ANDROID_HOME}" --licenses >/dev/null || true

  echo "Installing SDK packages: ${SDK_PACKAGES[*]}"
  if ! "${sdkmanager}" --sdk_root="${ANDROID_HOME}" --install "${SDK_PACKAGES[@]}"; then
    echo "WARN: sdkmanager reported a non-zero exit; verifying packages..."
  fi
  if [[ ! -d "${ANDROID_HOME}/platform-tools" ]]; then
    echo "FAIL: platform-tools missing after sdkmanager install." >&2
    exit 2
  fi
}

write_marker() {
  touch "${ANDROID_TOOLCHAIN_MARKER}"
  echo "Wrote marker: ${ANDROID_TOOLCHAIN_MARKER}"
}

install_node() {
  export NVM_DIR="${HOME}/.nvm"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck disable=SC1090
    source "${NVM_DIR}/nvm.sh"
  fi

  if command -v node >/dev/null 2>&1; then
    echo "Node present: $(node -v)"
    return 0
  fi

  echo "Installing nvm + Node.js 20 (user-local, no sudo)..."
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
  # shellcheck disable=SC1090
  source "${NVM_DIR}/nvm.sh"
  nvm install 20
  nvm alias default 20
  echo "Node installed: $(node -v)"
}

install_jdk
resolve_java_home
install_node
install_cmdline_tools
accept_licenses_and_install
write_marker

echo ""
echo "Android toolchain ready."
echo "  ANDROID_HOME=${ANDROID_HOME}"
echo "  JAVA_HOME=${JAVA_HOME:-}"
echo "  Node: $(command -v node >/dev/null && node -v || echo missing)"
echo "  Marker: ${ANDROID_TOOLCHAIN_MARKER}"
echo "Next: ./bin/ipabox build android"
