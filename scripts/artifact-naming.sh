#!/usr/bin/env bash
# Artifact naming, latest alias, retention, and build summary (iOS IPA / Android APK).
# shellcheck shell=bash

# Short git hash from the app source tree (7 chars). "nogit" if unavailable.
artifact_git_short() {
  local src="${APP_SOURCE_PATH:-${GROOVY_SOURCE_PATH:-/mnt/c/dev/groovy}}"
  local hash
  hash="$(git -C "${src}" rev-parse --short=7 HEAD 2>/dev/null || true)"
  if [[ -n "${hash}" ]]; then
    echo "${hash}"
  else
    echo "nogit"
  fi
}

# Deprecated alias.
artifact_groovy_git_short() {
  artifact_git_short
}

artifact_slug() {
  echo "${APP_SLUG:-groove}"
}

# Extension for a platform: ios -> ipa, android -> apk
artifact_ext() {
  local platform="$1"
  case "${platform}" in
    ios) echo "ipa" ;;
    android) echo "apk" ;;
    *) echo "bin" ;;
  esac
}

# Latest alias basename: {slug}-unsigned-latest.ipa or {slug}-release-latest.apk
artifact_latest_basename() {
  local platform="$1"
  local slug
  slug="$(artifact_slug)"
  case "${platform}" in
    ios) echo "${slug}-unsigned-latest.ipa" ;;
    android) echo "${slug}-release-latest.apk" ;;
    *) echo "${slug}-latest.$(artifact_ext "${platform}")" ;;
  esac
}

# {slug}-{hash7}-{YYYYMMDD-HHMMSS}.{ext}
artifact_filename() {
  local platform="$1"
  local git_short="$2"
  local timestamp="$3"
  local slug ext
  slug="$(artifact_slug)"
  ext="$(artifact_ext "${platform}")"
  echo "${slug}-${git_short}-${timestamp}.${ext}"
}

# Deprecated: groove-<hash7>-<YYYYMMDD-HHMMSS>.ipa
artifact_ipa_filename() {
  local git_short="$1"
  local timestamp="$2"
  artifact_filename ios "${git_short}" "${timestamp}"
}

artifact_human_size() {
  local path="$1"
  local bytes
  bytes="$(stat -c '%s' "${path}" 2>/dev/null || wc -c <"${path}")"
  if [[ "${bytes}" -ge 1073741824 ]]; then
    awk -v b="${bytes}" 'BEGIN { printf "%.1f GB", b/1073741824 }'
  elif [[ "${bytes}" -ge 1048576 ]]; then
    awk -v b="${bytes}" 'BEGIN { printf "%.0f MB", b/1048576 }'
  else
    echo "${bytes} B"
  fi
}

# Latest alias must be a real file on Windows (/mnt/c): Explorer shows WSL symlinks as 0 KB.
# Prefer a hard link; fall back to copy.
# Usage: artifact_publish_latest <output_path> <artifacts_dir> [platform]
artifact_publish_latest() {
  local output_path="$1"
  local artifacts_dir="$2"
  local platform="${3:-ios}"
  local latest_name latest_path
  latest_name="$(artifact_latest_basename "${platform}")"
  latest_path="${artifacts_dir}/${latest_name}"

  rm -f "${latest_path}" 2>/dev/null || true

  if ln "${output_path}" "${latest_path}" 2>/dev/null; then
    echo "hardlink"
    return 0
  fi

  cp -f "${output_path}" "${latest_path}"
  echo "copy"
}

# Delete oldest timestamped artifacts; keep ARTIFACTS_KEEP newest. Never delete -latest.
# Usage: artifact_prune_old <artifacts_dir> [platform]
artifact_prune_old() {
  local artifacts_dir="$1"
  local platform="${2:-ios}"
  local keep="${ARTIFACTS_KEEP:-5}"
  local deleted=0
  local slug ext latest_name
  slug="$(artifact_slug)"
  ext="$(artifact_ext "${platform}")"
  latest_name="$(artifact_latest_basename "${platform}")"

  if [[ ! "${keep}" =~ ^[0-9]+$ ]] || [[ "${keep}" -lt 0 ]]; then
    echo "0"
    return 0
  fi

  if [[ "${keep}" -eq 0 ]]; then
    mapfile -t to_delete < <(
      find "${artifacts_dir}" -maxdepth 1 -type f -name "${slug}-*.${ext}" ! -name "${latest_name}" -printf '%T@ %p\n' 2>/dev/null \
        | sort -n \
        | awk '{ $1=""; sub(/^ /,""); print }'
    )
    for f in "${to_delete[@]:-}"; do
      [[ -z "${f}" ]] && continue
      rm -f "${f}"
      deleted=$((deleted + 1))
    done
    echo "${deleted}"
    return 0
  fi

  mapfile -t ranked < <(
    find "${artifacts_dir}" -maxdepth 1 -type f -name "${slug}-*.${ext}" ! -name "${latest_name}" -printf '%T@ %p\n' 2>/dev/null \
      | sort -n \
      | awk '{ $1=""; sub(/^ /,""); print }'
  )

  local i=0
  local total=${#ranked[@]}
  # Keep the newest `keep` files; delete the oldest.
  local drop=$((total > keep ? total - keep : 0))
  for f in "${ranked[@]:-}"; do
    [[ -z "${f}" ]] && continue
    i=$((i + 1))
    if [[ "${i}" -le "${drop}" ]]; then
      rm -f "${f}"
      deleted=$((deleted + 1))
    fi
  done

  echo "${deleted}"
}

artifact_count_kept() {
  local artifacts_dir="$1"
  local platform="${2:-ios}"
  local slug ext latest_name
  slug="$(artifact_slug)"
  ext="$(artifact_ext "${platform}")"
  latest_name="$(artifact_latest_basename "${platform}")"
  find "${artifacts_dir}" -maxdepth 1 -type f -name "${slug}-*.${ext}" ! -name "${latest_name}" 2>/dev/null | wc -l | tr -d ' '
}

# Usage: artifact_write_manifest <output> <dir> <git> <ts> <latest_mode> <pruned> [platform]
artifact_write_manifest() {
  local output_path="$1"
  local artifacts_dir="$2"
  local git_short="$3"
  local timestamp="$4"
  local latest_mode="$5"
  local pruned="$6"
  local platform="${7:-ios}"
  local keep="${ARTIFACTS_KEEP:-5}"
  local basename_ file_bytes kept manifest latest_name

  basename_="$(basename "${output_path}")"
  file_bytes="$(stat -c '%s' "${output_path}" 2>/dev/null || wc -c <"${output_path}")"
  kept="$(artifact_count_kept "${artifacts_dir}" "${platform}")"
  latest_name="$(artifact_latest_basename "${platform}")"
  manifest="${artifacts_dir}/${latest_name%.*}.json"
  # groove-unsigned-latest.ipa → groove-unsigned-latest.json
  if [[ "${latest_name}" == *.ipa ]]; then
    manifest="${artifacts_dir}/${latest_name%.ipa}.json"
  elif [[ "${latest_name}" == *.apk ]]; then
    manifest="${artifacts_dir}/${latest_name%.apk}.json"
  fi

  GIT_SHORT="${git_short}" BASENAME="${basename_}" OUTPUT_PATH="${output_path}" \
  FILE_BYTES="${file_bytes}" TIMESTAMP="${timestamp}" LATEST_MODE="${latest_mode}" \
  PRUNED="${pruned}" KEEP="${keep}" KEPT="${kept}" MANIFEST="${manifest}" \
  LATEST_ALIAS="${latest_name}" PLATFORM="${platform}" SLUG="$(artifact_slug)" \
  python3 - <<'PY'
import json, os
from datetime import datetime, timezone

ts = os.environ["TIMESTAMP"]
try:
    built_at = datetime.strptime(ts, "%Y%m%d-%H%M%S").replace(tzinfo=timezone.utc).isoformat()
except ValueError:
    built_at = ts

platform = os.environ["PLATFORM"]
path = os.path.abspath(os.environ["OUTPUT_PATH"])
data = {
    "platform": platform,
    "slug": os.environ["SLUG"],
    "artifact_file": os.environ["BASENAME"],
    "artifact_path": path,
    "bytes": int(os.environ["FILE_BYTES"]),
    "git_short": os.environ["GIT_SHORT"],
    "built_at": built_at,
    "latest_alias": os.environ["LATEST_ALIAS"],
    "latest_mode": os.environ["LATEST_MODE"],
    "artifacts_keep": int(os.environ["KEEP"]),
    "artifacts_kept": int(os.environ["KEPT"]),
    "artifacts_pruned": int(os.environ["PRUNED"]),
}
# iOS compat keys
if platform == "ios":
    data["ipa_file"] = os.environ["BASENAME"]
    data["ipa_path"] = path
with open(os.environ["MANIFEST"], "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
}

# Usage: artifact_print_summary <output> <dir> <git> <latest_mode> <pruned> [platform]
artifact_print_summary() {
  local output_path="$1"
  local artifacts_dir="$2"
  local git_short="$3"
  local latest_mode="$4"
  local pruned="$5"
  local platform="${6:-ios}"
  local keep="${ARTIFACTS_KEEP:-5}"
  local size kept latest_name latest_path latest_bytes label

  size="$(artifact_human_size "${output_path}")"
  kept="$(artifact_count_kept "${artifacts_dir}" "${platform}")"
  latest_name="$(artifact_latest_basename "${platform}")"
  latest_path="${artifacts_dir}/${latest_name}"
  latest_bytes="$(stat -c '%s' "${latest_path}" 2>/dev/null || echo 0)"
  case "${platform}" in
    ios) label="IPA" ;;
    android) label="APK" ;;
    *) label="Artifact" ;;
  esac

  echo ""
  echo "Build complete."
  echo "  Platform: ${platform}"
  echo "  Git:      ${git_short} (from ${APP_SOURCE_PATH:-${GROOVY_SOURCE_PATH:-}})"
  echo "  ${label}:      ${output_path} (${size})"
  echo "  Latest:   ${latest_path} (${latest_mode}; ${latest_bytes} bytes)"
  if [[ "${latest_mode}" == "hardlink" ]]; then
    echo "            Same file as the timestamped artifact — not a 0 KB symlink."
  else
    echo "            Full copy of the timestamped artifact (hard link unavailable on this filesystem)."
  fi
  echo "  Manifest: ${artifacts_dir}/${latest_name%.*}.json"
  if [[ "${pruned}" -gt 0 ]]; then
    echo "  Retention: kept ${kept} build(s), deleted ${pruned} older (ARTIFACTS_KEEP=${keep})"
  else
    echo "  Retention: ${kept} build(s) on disk (ARTIFACTS_KEEP=${keep}, nothing pruned)"
  fi
  if [[ "${latest_bytes}" -eq 0 ]]; then
    echo ""
    echo "  WARNING: ${latest_name} is 0 bytes — use the timestamped artifact above or check the manifest."
  fi
  echo ""
  if [[ "${platform}" == "ios" ]]; then
    echo "Sideload with Sideloadly or your existing workflow."
  elif [[ "${platform}" == "android" ]]; then
    echo "Install with: adb install ${latest_path}"
  fi
}
