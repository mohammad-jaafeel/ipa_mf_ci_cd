#!/usr/bin/env bash
set -euo pipefail

# Runs on the macOS guest via SSH. Mirrors GitHub Actions build-ipa.yml (unsigned).

set -euo pipefail

BUILD_ROOT="${1:-/Users/user/builds/groove}"
cd "${BUILD_ROOT}"

# SSH sessions default to ASCII-8BIT; CocoaPods requires UTF-8.
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export LANGUAGE=en_US.UTF-8

export NVM_DIR="${HOME}/.nvm"
if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
  # shellcheck disable=SC1090
  source "${NVM_DIR}/nvm.sh"
fi

if [[ -f /opt/homebrew/bin/brew ]]; then
  # shellcheck disable=SC1091
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -f /usr/local/bin/brew ]]; then
  # shellcheck disable=SC1091
  eval "$(/usr/local/bin/brew shellenv)"
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js not found. Run provision-guest.sh first." >&2
  exit 1
fi

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode not found. Run provision-guest.sh first." >&2
  exit 1
fi

if ! command -v pod >/dev/null 2>&1; then
  echo "CocoaPods (pod) not found. Run provision-guest.sh first." >&2
  exit 1
fi

echo "=== npm ci ==="
chmod -R u+w node_modules 2>/dev/null || true
rm -rf node_modules
npm ci

echo "=== npm test ==="
npm test

echo "=== expo prebuild ==="
# Sync excludes .git; Expo warns without a repo. Ephemeral snapshot silences it.
if [[ ! -d .git ]]; then
  git init -q
  git -c user.email=ipabox@local -c user.name=ipabox add -A
  git -c user.email=ipabox@local -c user.name=ipabox commit -q -m "ipabox build snapshot" 2>/dev/null || true
fi
npx expo prebuild --platform ios --clean

echo "=== pod install ==="
cd ios
pod install
cd ..

echo "=== Xcode system components ==="
BUILD_ROOT="${BUILD_ROOT}" bash "${BUILD_ROOT}/fix-xcode-components.sh"

echo "=== xcodebuild (unsigned) ==="
xcodebuild \
  -workspace ios/groove.xcworkspace \
  -scheme groove \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="" \
  build

echo "=== package IPA ==="
rm -rf Payload groove-unsigned.ipa
mkdir -p Payload
cp -r build/Build/Products/Release-iphoneos/groove.app Payload/
zip -r groove-unsigned.ipa Payload

echo "Built ${BUILD_ROOT}/groove-unsigned.ipa"
