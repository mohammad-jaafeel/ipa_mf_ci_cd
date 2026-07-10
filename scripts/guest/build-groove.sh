#!/usr/bin/env bash
set -euo pipefail

# Runs on the macOS guest via SSH. Mirrors GitHub Actions build-ipa.yml (unsigned).

set -euo pipefail

BUILD_ROOT="${1:-/Users/user/builds/groove}"
cd "${BUILD_ROOT}"

export NVM_DIR="${HOME}/.nvm"
if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
  # shellcheck disable=SC1090
  source "${NVM_DIR}/nvm.sh"
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js not found. Run provision-guest.sh first." >&2
  exit 1
fi

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode not found. Run provision-guest.sh first." >&2
  exit 1
fi

echo "=== npm ci ==="
npm ci

echo "=== npm test ==="
npm test

echo "=== expo prebuild ==="
npx expo prebuild --platform ios --clean

echo "=== pod install ==="
cd ios
pod install
cd ..

echo "=== xcodebuild (unsigned) ==="
xcodebuild \
  -workspace ios/groove.xcworkspace \
  -scheme groove \
  -configuration Release \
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
