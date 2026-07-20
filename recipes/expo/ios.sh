#!/usr/bin/env bash
set -euo pipefail

# Expo iOS recipe — runs on the macOS guest via SSH.
# Env: IOS_SCHEME, IOS_WORKSPACE, IOS_APP_NAME (defaults from APP_SLUG / groove).

BUILD_ROOT="${1:-/Users/user/builds/groove}"
cd "${BUILD_ROOT}"

IOS_SCHEME="${IOS_SCHEME:-groove}"
IOS_WORKSPACE="${IOS_WORKSPACE:-ios/${IOS_SCHEME}.xcworkspace}"
IOS_APP_NAME="${IOS_APP_NAME:-${IOS_SCHEME}}"

# shellcheck source=build-cache.sh
source "${BUILD_ROOT}/build-cache.sh"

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

if [[ "${BUILD_CLEAN}" == "1" ]]; then
  cache_wipe_all
fi

if cache_should_skip_npm_ci; then
  echo "=== npm ci (skipped — lockfile unchanged, node_modules cached) ==="
  cache_note "npm: hit (lockfile unchanged)"
else
  echo "=== npm ci ==="
  chmod -R u+w node_modules 2>/dev/null || true
  rm -rf node_modules
  npm ci
  cache_write npm "$(cache_fingerprint_npm)"
  cache_note "npm: miss (fresh install)"
fi

echo "=== npm test ==="
npm test

echo "=== expo prebuild ==="
if [[ ! -d .git ]]; then
  git init -q
  git -c user.email=ipabox@local -c user.name=ipabox add -A
  git -c user.email=ipabox@local -c user.name=ipabox commit -q -m "ipabox build snapshot" 2>/dev/null || true
fi

if cache_should_skip_prebuild; then
  echo "=== expo prebuild (skipped — app config / native deps unchanged, ios/ cached) ==="
  cache_note "prebuild: hit (ios/ reused)"
else
  if [[ -d ios ]]; then
    echo "Native config changed — regenerating ios/ (expo prebuild --clean)"
    npx expo prebuild --platform ios --clean
  else
    echo "First prebuild — generating ios/"
    npx expo prebuild --platform ios
  fi
  cache_write prebuild "$(cache_fingerprint_prebuild)"
  cache_note "prebuild: miss (regenerated ios/)"
fi

echo "=== pod install ==="
cd ios
pod install
cd ..

echo "=== Xcode system components ==="
BUILD_ROOT="${BUILD_ROOT}" IOS_SCHEME="${IOS_SCHEME}" IOS_WORKSPACE="${IOS_WORKSPACE}" \
  bash "${BUILD_ROOT}/fix-xcode-components.sh"

echo "=== xcodebuild (unsigned) ==="
if [[ -d build ]]; then
  cache_note "xcode: incremental (derived data in build/)"
else
  cache_note "xcode: cold (no derived data yet)"
fi

xcodebuild \
  -workspace "${IOS_WORKSPACE}" \
  -scheme "${IOS_SCHEME}" \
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
IPA_NAME="${IOS_APP_NAME}-unsigned.ipa"
rm -rf Payload "${IPA_NAME}"
mkdir -p Payload
cp -R "build/Build/Products/Release-iphoneos/${IOS_APP_NAME}.app" Payload/
zip -r "${IPA_NAME}" Payload

cache_print_summary

echo "Built ${BUILD_ROOT}/${IPA_NAME}"
