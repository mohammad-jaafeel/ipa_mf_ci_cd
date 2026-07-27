#!/usr/bin/env bash
# Expo Android recipe — runs on WSL (no macOS VM).
# Env: APP_SLUG, ANDROID_HOME, ANDROID_VARIANT, BUILD_CACHE, IPABOX_BUILD_CLEAN
set -euo pipefail

BUILD_ROOT="${1:-}"
if [[ -z "${BUILD_ROOT}" || ! -d "${BUILD_ROOT}" ]]; then
  echo "Usage: android.sh <build-root>" >&2
  exit 1
fi
cd "${BUILD_ROOT}"

APP_SLUG="${APP_SLUG:-groove}"
ANDROID_HOME="${ANDROID_HOME:-${HOME}/.local/share/android-sdk}"
ANDROID_VARIANT="${ANDROID_VARIANT:-release}"
export ANDROID_HOME
export ANDROID_SDK_ROOT="${ANDROID_HOME}"

# shellcheck source=../build-cache-wsl.sh
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# When run from recipes/expo/, cache lives at scripts/build-cache-wsl.sh
if [[ -f "${SCRIPT_DIR}/../../scripts/build-cache-wsl.sh" ]]; then
  # shellcheck disable=SC1091
  source "${SCRIPT_DIR}/../../scripts/build-cache-wsl.sh"
elif [[ -f "${BUILD_ROOT}/build-cache-wsl.sh" ]]; then
  # shellcheck disable=SC1091
  source "${BUILD_ROOT}/build-cache-wsl.sh"
else
  echo "build-cache-wsl.sh not found" >&2
  exit 1
fi

# Orchestrator exports IPABOX_BUILD_CLEAN; cache helpers also set BUILD_CLEAN on source.
# Re-assert so clean wipe does not depend only on that side effect.
BUILD_CLEAN="${IPABOX_BUILD_CLEAN:-${BUILD_CLEAN:-0}}"

if [[ -n "${JAVA_HOME:-}" ]]; then
  export PATH="${JAVA_HOME}/bin:${PATH}"
fi
export PATH="${ANDROID_HOME}/platform-tools:${ANDROID_HOME}/cmdline-tools/latest/bin:${PATH}"

if ! command -v node >/dev/null 2>&1; then
  # Prefer nvm if present
  export NVM_DIR="${HOME}/.nvm"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck disable=SC1090
    source "${NVM_DIR}/nvm.sh"
  fi
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js not found. Install Node 20+ on WSL." >&2
  exit 1
fi

if ! command -v java >/dev/null 2>&1; then
  echo "Java not found. Run: ./bin/ipabox provision android" >&2
  exit 1
fi

if [[ ! -d "${ANDROID_HOME}/platform-tools" ]]; then
  echo "Android SDK incomplete at ${ANDROID_HOME}. Run: ./bin/ipabox provision android" >&2
  exit 1
fi

if [[ "${IPABOX_BUILD_CLEAN:-${BUILD_CLEAN:-0}}" == "1" ]]; then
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

echo "=== expo prebuild (android) ==="
if [[ ! -d .git ]]; then
  git init -q
  git -c user.email=ipabox@local -c user.name=ipabox add -A
  git -c user.email=ipabox@local -c user.name=ipabox commit -q -m "ipabox build snapshot" 2>/dev/null || true
fi

if cache_should_skip_prebuild_android; then
  echo "=== expo prebuild (skipped — config unchanged, android/ cached) ==="
  cache_note "prebuild: hit (android/ reused)"
else
  if [[ -d android ]]; then
    echo "Native config changed — regenerating android/ (expo prebuild --clean)"
    npx expo prebuild --platform android --clean
  else
    echo "First prebuild — generating android/"
    npx expo prebuild --platform android
  fi
  cache_write prebuild-android "$(cache_fingerprint_prebuild)"
  cache_note "prebuild: miss (regenerated android/)"
fi

echo "=== gradle assemble (${ANDROID_VARIANT}) ==="
cd android
chmod +x ./gradlew

# Harden local builds: more heap, phone ABI only.
PROP_FILE="gradle.properties"
touch "${PROP_FILE}"
# Ensure trailing newline so appends cannot glue onto the previous key (breaks Expo inline-modules JSON).
if [[ -s "${PROP_FILE}" ]] && [[ "$(tail -c1 "${PROP_FILE}" | wc -l)" -eq 0 ]]; then
  printf '\n' >>"${PROP_FILE}"
fi
# Repair a known corruption from earlier appends without a newline.
if grep -q 'expo.inlineModules.watchedDirectories=\[\]kotlin.jvm' "${PROP_FILE}" 2>/dev/null; then
  sed -i 's/expo.inlineModules.watchedDirectories=\[\]kotlin.jvm.target.validation.mode=warning/expo.inlineModules.watchedDirectories=[]\nkotlin.jvm.target.validation.mode=warning/' "${PROP_FILE}"
fi
grep -q '^kotlin.jvm.target.validation.mode=' "${PROP_FILE}" 2>/dev/null \
  || echo 'kotlin.jvm.target.validation.mode=warning' >>"${PROP_FILE}"
grep -q '^reactNativeArchitectures=' "${PROP_FILE}" 2>/dev/null \
  || echo 'reactNativeArchitectures=arm64-v8a' >>"${PROP_FILE}"
if ! grep -q '^org.gradle.jvmargs=' "${PROP_FILE}" 2>/dev/null; then
  echo 'org.gradle.jvmargs=-Xmx4096m -XX:MaxMetaspaceSize=512m -Dfile.encoding=UTF-8' >>"${PROP_FILE}"
fi

# Remove broken afterEvaluate inject from a previous ipabox attempt (if present).
if [[ -f build.gradle ]] && grep -q 'ipabox-jvm-target-17' build.gradle; then
  python3 - <<'PY'
from pathlib import Path
p = Path("build.gradle")
text = p.read_text(encoding="utf-8")
marker = "// ipabox-jvm-target-17"
if marker in text:
    p.write_text(text.split(marker)[0].rstrip() + "\n", encoding="utf-8")
PY
fi

# Bump third-party modules stuck on Java/Kotlin 11 → 17 (e.g. @motiz88/react-native-midi).
python3 - <<'PY'
from pathlib import Path
root = Path("..") / "node_modules"
if not root.is_dir():
    raise SystemExit(0)
replacements = [
    ("JavaVersion.VERSION_11", "JavaVersion.VERSION_17"),
    ("jvmTarget = JavaVersion.VERSION_11.majorVersion", 'jvmTarget = "17"'),
    ("jvmTarget = '11'", 'jvmTarget = "17"'),
    ('jvmTarget = "11"', 'jvmTarget = "17"'),
]
patched = 0
for gradle in root.rglob("android/build.gradle"):
    text = gradle.read_text(encoding="utf-8", errors="ignore")
    orig = text
    for a, b in replacements:
        text = text.replace(a, b)
    if text != orig:
        gradle.write_text(text, encoding="utf-8")
        patched += 1
        print(f"  patched JVM 17: {gradle}")
print(f"Patched {patched} android/build.gradle file(s) for JVM 17")
PY

export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=8192}"
export ANDROID_HOME ANDROID_SDK_ROOT
export PATH="${JAVA_HOME:+${JAVA_HOME}/bin:}${PATH}"

GRADLE_TASK="assembleRelease"
if [[ "${ANDROID_VARIANT}" == "debug" ]]; then
  GRADLE_TASK="assembleDebug"
fi

# Local unsigned iteration: prefer configured variant; fall back to debug APK.
set +e
./gradlew "${GRADLE_TASK}" --no-daemon
gradle_rc=$?
set -e

APK_SRC=""
if [[ "${gradle_rc}" -eq 0 ]]; then
  if [[ "${ANDROID_VARIANT}" == "debug" ]]; then
    APK_SRC="$(find app/build/outputs/apk/debug -name '*.apk' 2>/dev/null | head -n 1 || true)"
  else
    APK_SRC="$(find app/build/outputs/apk/release -name '*.apk' 2>/dev/null | head -n 1 || true)"
  fi
fi

if [[ -z "${APK_SRC}" || ! -f "${APK_SRC}" ]]; then
  echo "Configured assemble did not produce an APK (rc=${gradle_rc}). Trying assembleDebug for local sideload..."
  ./gradlew assembleDebug --no-daemon
  APK_SRC="$(find app/build/outputs/apk/debug -name '*.apk' 2>/dev/null | head -n 1 || true)"
fi

if [[ -z "${APK_SRC}" || ! -f "${APK_SRC}" ]]; then
  echo "FAIL: no APK produced under android/app/build/outputs/apk/" >&2
  exit 4
fi

OUT_APK="${BUILD_ROOT}/${APP_SLUG}-unsigned.apk"
cp -f "${APK_SRC}" "${OUT_APK}"
cd ..

cache_print_summary
echo "Built ${OUT_APK}"
