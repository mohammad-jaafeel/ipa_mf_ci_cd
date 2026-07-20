#!/usr/bin/env bash
# Install Xcode system packages + iOS platform for xcodebuild device builds.
# Safe to run multiple times. Needs passwordless sudo on the guest.
#
# Optional env: BUILD_ROOT — path to synced Expo project (for destination check)

set -euo pipefail

guest_sudo() {
  sudo "$@"
}

core_simulator_ready() {
  [[ -e /Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/CoreSimulator ]]
}

iphoneos_sdk_version() {
  xcodebuild -showsdks 2>/dev/null \
    | sed -n 's/.*-sdk iphoneos\([0-9][0-9.]*\).*/\1/p' \
    | head -n 1
}

xcode_major_version() {
  xcodebuild -version 2>/dev/null | head -n 1 | sed -n 's/Xcode \([0-9]*\).*/\1/p'
}

ios_device_destination_ready() {
  local root="${BUILD_ROOT:-}"
  local scheme="${IOS_SCHEME:-groove}"
  local workspace="${IOS_WORKSPACE:-ios/${scheme}.xcworkspace}"
  local out

  if [[ -z "${root}" || ! -d "${root}/ios" ]]; then
    return 1
  fi

  out="$(
    cd "${root}" && xcodebuild -workspace "${workspace}" -scheme "${scheme}" -showdestinations 2>&1 || true
  )"

  if echo "${out}" | grep -q "is not installed"; then
    return 1
  fi

  if echo "${out}" | grep -q "Found no destinations"; then
    return 1
  fi

  if echo "${out}" | grep -q "platform:iOS"; then
    return 0
  fi

  return 1
}

download_ios_platform() {
  local version="$1"
  local log="${HOME}/ios-platform-download.log"
  local major

  major="$(xcode_major_version || true)"

  echo "Downloading iOS ${version} platform (see ${log})..."

  # Xcode 16.x: -downloadPlatform iOS -buildVersion X.Y only
  # Xcode 26+: also supports -architectureVariant
  if [[ "${major}" -ge 26 ]]; then
    for arch in universal arm64; do
      echo "Trying architectureVariant=${arch}..." | tee -a "${log}"
      if xcodebuild -downloadPlatform iOS -buildVersion "${version}" -architectureVariant "${arch}" 2>&1 | tee -a "${log}"; then
        return 0
      fi
    done
  fi

  xcodebuild -downloadPlatform iOS -buildVersion "${version}" 2>&1 | tee -a "${log}"
}

install_xcode_system_packages() {
  local pkg_dir="/Applications/Xcode.app/Contents/Resources/Packages"
  if [[ ! -d "${pkg_dir}" ]]; then
    echo "Xcode Packages directory not found: ${pkg_dir}" >&2
    return 1
  fi

  if core_simulator_ready; then
    echo "Xcode system packages already installed."
    return 0
  fi

  echo "Installing Xcode system packages (CoreSimulator, device support)..."
  local pkg
  for pkg in XcodeSystemResources MobileDevice MobileDeviceDevelopment; do
    if [[ -f "${pkg_dir}/${pkg}.pkg" ]]; then
      echo "  → ${pkg}.pkg"
      guest_sudo installer -pkg "${pkg_dir}/${pkg}.pkg" -target /
    fi
  done

  guest_sudo xcodebuild -runFirstLaunch >/dev/null 2>&1 || true

  if ! core_simulator_ready; then
    echo "CoreSimulator still missing after package install." >&2
    return 1
  fi

  echo "Xcode system packages ready."
}

install_ios_platform() {
  local version marker log
  marker="${HOME}/.ipabox-ios-platform-ready"
  log="${HOME}/ios-platform-download.log"

  if ios_device_destination_ready; then
    echo "iOS device platform ready for xcodebuild."
    touch "${marker}"
    return 0
  fi

  version="$(iphoneos_sdk_version || true)"
  if [[ -z "${version}" ]]; then
    version="18.5"
  fi

  echo "iOS ${version} platform component missing (SDK headers alone are not enough)."
  echo "Downloading iOS ${version} platform (30–60+ minutes)..."

  if ! download_ios_platform "${version}"; then
    echo "Platform download command failed. Check ${log}" >&2
  fi

  if ios_device_destination_ready; then
    touch "${marker}"
    echo "iOS platform ready."
    return 0
  fi

  cat >&2 <<MSG

Platform download did not finish. Options:

A) Wait for background download (if running):
   tail -f ~/ios-platform-download.log

B) On the Mac (VNC with TigerVNC Viewer → 127.0.0.1:5999):
   1. Open Xcode.app (16.4 works on this macOS)
   2. Xcode → Settings → Platforms (or Components)
   3. Install **iOS ${version}**

Then re-run: ./bin/ipabox build

MSG
  return 1
}

install_xcode_system_packages
install_ios_platform
