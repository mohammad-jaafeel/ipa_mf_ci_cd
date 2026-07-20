#!/usr/bin/env bash
# Incremental build cache helpers (runs on macOS guest).
# shellcheck shell=bash

CACHE_DIR="${BUILD_ROOT}/.ipabox-cache"
BUILD_CACHE="${BUILD_CACHE:-1}"
BUILD_CLEAN="${IPABOX_BUILD_CLEAN:-0}"
IOS_WORKSPACE="${IOS_WORKSPACE:-ios/groove.xcworkspace}"

cache_enabled() {
  [[ "${BUILD_CLEAN}" != "1" && "${BUILD_CACHE}" != "0" ]]
}

cache_init() {
  mkdir -p "${CACHE_DIR}"
}

cache_read() {
  local key="$1"
  local file="${CACHE_DIR}/${key}.fingerprint"
  [[ -f "${file}" ]] && cat "${file}" || true
}

cache_write() {
  local key="$1"
  local value="$2"
  cache_init
  printf '%s' "${value}" >"${CACHE_DIR}/${key}.fingerprint"
}

cache_fingerprint_file() {
  sha256sum "$1" 2>/dev/null | awk '{print $1}' || true
}

cache_fingerprint_npm() {
  if [[ ! -f package-lock.json ]]; then
    echo "missing-lock"
    return
  fi
  cache_fingerprint_file package-lock.json
}

cache_fingerprint_prebuild() {
  local tmp
  tmp="$(mktemp)"
  local files=(
    package-lock.json
    app.json
    app.config.js
    app.config.ts
    app.config.mjs
    babel.config.js
    index.js
    nativeEntry.js
  )
  for f in "${files[@]}"; do
    [[ -f "${f}" ]] && cat "${f}" >>"${tmp}"
  done
  # Optional extra paths (space-separated) for app-specific native modules.
  if [[ -n "${PREBUILD_EXTRA_PATHS:-}" ]]; then
    local extra
    for extra in ${PREBUILD_EXTRA_PATHS}; do
      [[ -f "${extra}" ]] && cat "${extra}" >>"${tmp}"
    done
  fi
  if [[ ! -s "${tmp}" ]]; then
    rm -f "${tmp}"
    echo "missing-prebuild-inputs"
    return
  fi
  sha256sum "${tmp}" | awk '{print $1}'
  rm -f "${tmp}"
}

cache_wipe_all() {
  echo "=== build cache: clean (full rebuild) ==="
  chmod -R u+w node_modules ios build "${CACHE_DIR}" 2>/dev/null || true
  rm -rf node_modules ios build "${CACHE_DIR}"
}

cache_should_skip_npm_ci() {
  if ! cache_enabled; then
    return 1
  fi
  [[ -d node_modules ]] || return 1
  [[ -f node_modules/.package-lock.json || -f node_modules/expo/package.json ]] || return 1
  local fp stored
  fp="$(cache_fingerprint_npm)"
  stored="$(cache_read npm)"
  [[ -n "${fp}" && "${fp}" == "${stored}" ]]
}

cache_should_skip_prebuild() {
  if ! cache_enabled; then
    return 1
  fi
  [[ -f ios/Podfile && -d "${IOS_WORKSPACE}" ]] || return 1
  local fp stored
  fp="$(cache_fingerprint_prebuild)"
  stored="$(cache_read prebuild)"
  [[ -n "${fp}" && "${fp}" == "${stored}" ]]
}

cache_note() {
  CACHE_SUMMARY+=("$1")
}

cache_print_summary() {
  if [[ ${#CACHE_SUMMARY[@]} -eq 0 ]]; then
    return
  fi
  echo ""
  echo "Build cache:"
  for line in "${CACHE_SUMMARY[@]}"; do
    echo "  ${line}"
  done
  if [[ "${BUILD_CLEAN}" == "1" ]]; then
    echo "  (full clean — BUILD_CACHE ignored)"
  elif [[ "${BUILD_CACHE}" == "0" ]]; then
    echo "  (BUILD_CACHE=0 — every step ran fresh)"
  fi
}

CACHE_SUMMARY=()
