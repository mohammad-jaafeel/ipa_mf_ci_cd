#!/usr/bin/env bash
# Download iOS platform for xcodebuild (run on Mac guest). Safe to re-run.
set -euo pipefail

VERSION="${1:-}"
LOG="${HOME}/ios-platform-download.log"

if [[ -z "${VERSION}" ]]; then
  VERSION="$(xcodebuild -showsdks 2>/dev/null | sed -n 's/.*-sdk iphoneos\([0-9][0-9.]*\).*/\1/p' | head -n 1)"
fi
[[ -n "${VERSION}" ]] || VERSION="18.5"

echo "Downloading iOS ${VERSION} platform to log: ${LOG}"
echo "Started: $(date)" | tee "${LOG}"
exec xcodebuild -downloadPlatform iOS -buildVersion "${VERSION}" 2>&1 | tee -a "${LOG}"
