#!/usr/bin/env bash
# Shared helpers for the ipabox CLI (JSON output, VM state).

ipabox_json_enabled() {
  [[ "${IPABOX_JSON:-0}" == "1" ]]
}

ipabox_container_state() {
  if ! docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "^${DOCKER_OSX_CONTAINER}$"; then
    echo "missing"
    return
  fi
  docker inspect "${DOCKER_OSX_CONTAINER}" --format '{{.State.Status}}' 2>/dev/null || echo "unknown"
}

ipabox_container_running() {
  [[ "$(ipabox_container_state)" == "running" ]]
}

ipabox_qemu_running() {
  ipabox_container_running && docker top "${DOCKER_OSX_CONTAINER}" 2>/dev/null | grep -q qemu-system-x86_64
}

ipabox_ssh_ready() {
  sshpass -p "${OSX_SSH_PASS}" ssh \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=3 \
    -p "${OSX_SSH_PORT}" \
    "${OSX_SSH_USER}@${OSX_SSH_HOST}" \
    "echo ready" >/dev/null 2>&1
}

ipabox_toolchain_ready() {
  ipabox_ssh_ready && ssh_guest "test -f '${GUEST_TOOLCHAIN_MARKER}' -o -f '${GUEST_HOME}/.groove-toolchain-ready' -o -f '${GUEST_HOME}/.ipabox-toolchain-ready' && xcodebuild -version >/dev/null 2>&1"
}

ipabox_disk_bytes() {
  local disk="${OSX_DISK_IMAGE}"
  if [[ -f "${disk}" ]]; then
    stat -c '%s' "${disk}" 2>/dev/null || wc -c <"${disk}"
  else
    echo 0
  fi
}

ipabox_container_meta() {
  docker inspect "${DOCKER_OSX_CONTAINER}" --format \
    '{{.State.Status}}|{{.RestartCount}}|{{.State.OOMKilled}}|{{.State.ExitCode}}|{{.State.StartedAt}}' 2>/dev/null \
    || echo "missing|0|false|0|"
}

ipabox_status_json() {
  local meta status restarts oom exit_code started_at cpu ssh_ready qemu toolchain disk_bytes kvm

  meta="$(ipabox_container_meta)"
  IFS='|' read -r status restarts oom exit_code started_at <<<"${meta}"
  cpu="$(docker stats "${DOCKER_OSX_CONTAINER}" --no-stream --format '{{.CPUPerc}}' 2>/dev/null || echo '')"
  disk_bytes="$(ipabox_disk_bytes)"
  kvm="false"
  has_kvm && kvm="true"
  ssh_ready="false"
  ipabox_ssh_ready && ssh_ready="true"
  qemu="false"
  ipabox_qemu_running && qemu="true"
  toolchain="false"
  [[ "${ssh_ready}" == "true" ]] && ipabox_toolchain_ready && toolchain="true"
  running="false"
  [[ "${status}" == "running" ]] && running="true"

  DISK_PATH="${OSX_DISK_IMAGE}" \
  STATUS="${status}" RUNNING="${running}" RESTARTS="${restarts}" OOM="${oom}" \
  EXIT_CODE="${exit_code}" STARTED_AT="${started_at}" KVM="${kvm}" QEMU="${qemu}" \
  SSH_READY="${ssh_ready}" TOOLCHAIN="${toolchain}" CPU="${cpu}" DISK_BYTES="${disk_bytes}" \
  SSH_HOST="${OSX_SSH_HOST}" SSH_PORT="${OSX_SSH_PORT}" SSH_USER="${OSX_SSH_USER}" \
  python3 - <<'PY'
import json, os
print(json.dumps({
    "container": os.environ["STATUS"],
    "running": os.environ["RUNNING"] == "true",
    "restart_count": int(os.environ.get("RESTARTS") or 0),
    "oom_killed": os.environ.get("OOM", "false").lower() == "true",
    "exit_code": int(os.environ.get("EXIT_CODE") or 0),
    "started_at": os.environ.get("STARTED_AT", ""),
    "kvm": os.environ.get("KVM") == "true",
    "qemu_running": os.environ.get("QEMU") == "true",
    "ssh_ready": os.environ.get("SSH_READY") == "true",
    "toolchain_ready": os.environ.get("TOOLCHAIN") == "true",
    "cpu_percent": os.environ.get("CPU", ""),
    "ssh": {
        "host": os.environ["SSH_HOST"],
        "port": int(os.environ["SSH_PORT"]),
        "user": os.environ["SSH_USER"],
    },
    "disk": {
        "path": os.environ["DISK_PATH"],
        "bytes": int(os.environ.get("DISK_BYTES") or 0),
    },
    "vnc": "localhost:5999",
}, indent=2))
PY
}

ipabox_doctor_json() {
  local docker_ok=false deps_ok=true free_gb=0 disk_ok=false kvm_ok=false kvm_exists=false kvm_group=false
  local android_java=false android_sdk=false android_toolchain=false

  command -v docker >/dev/null && docker info >/dev/null 2>&1 && docker_ok=true
  kvm_device_exists && kvm_exists=true
  has_kvm && kvm_ok=true
  kvm_needs_group && kvm_group=true
  for bin in sshpass rsync zip; do
    command -v "${bin}" >/dev/null || deps_ok=false
  done
  free_gb="$(df -BG "${REPO_ROOT}" 2>/dev/null | awk 'NR==2 {gsub(/G/,"",$4); print $4}' || echo 0)"
  [[ "${free_gb}" -ge 64 ]] && disk_ok=true

  if command -v java >/dev/null 2>&1 || [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]]; then
    android_java=true
  elif [[ -x "${HOME}/.local/share/ipabox-jdk/jdk-17/bin/java" ]]; then
    android_java=true
  fi
  if [[ -d "${ANDROID_HOME:-}/platform-tools" ]]; then
    android_sdk=true
  fi
  if [[ -f "${ANDROID_TOOLCHAIN_MARKER:-${HOME}/.ipabox-android-ready}" ]]; then
    android_toolchain=true
  fi

  DOCKER_OK="${docker_ok}" KVM_OK="${kvm_ok}" KVM_EXISTS="${kvm_exists}" KVM_GROUP_NEEDED="${kvm_group}" DEPS_OK="${deps_ok}" \
  DISK_OK="${disk_ok}" FREE_GB="${free_gb}" REPO="${REPO_ROOT}" \
  ANDROID_JAVA="${android_java}" ANDROID_SDK="${android_sdk}" ANDROID_TOOLCHAIN="${android_toolchain}" \
  python3 - <<'PY'
import json, os
ok = os.environ["DOCKER_OK"] == "true" and os.environ["DEPS_OK"] == "true"
print(json.dumps({
    "ok": ok,
    "docker": os.environ["DOCKER_OK"] == "true",
    "kvm": os.environ["KVM_OK"] == "true",
    "kvm_device": os.environ["KVM_EXISTS"] == "true",
    "kvm_group_needed": os.environ["KVM_GROUP_NEEDED"] == "true",
    "dependencies": os.environ["DEPS_OK"] == "true",
    "disk_free_gb": int(os.environ.get("FREE_GB") or 0),
    "disk_ok": os.environ["DISK_OK"] == "true",
    "wsl": True,
    "repo": os.environ["REPO"],
    "android": {
        "java": os.environ["ANDROID_JAVA"] == "true",
        "sdk": os.environ["ANDROID_SDK"] == "true",
        "toolchain_ready": os.environ["ANDROID_TOOLCHAIN"] == "true",
    },
}, indent=2))
PY
}

ipabox_result_json() {
  local ok="$1"
  local artifact_path="${2:-}"
  local message="${3:-}"
  local platform="${4:-ios}"

  OK="${ok}" ARTIFACT_PATH="${artifact_path}" MESSAGE="${message}" PLATFORM="${platform}" \
  ARTIFACT_META="${ARTIFACT_META:-}" \
  python3 - <<'PY'
import json, os

artifact_path = os.environ.get("ARTIFACT_PATH") or None
platform = os.environ.get("PLATFORM") or "ios"
data = {
    "ok": os.environ["OK"] == "true",
    "platform": platform,
    "artifact_path": artifact_path,
    "message": os.environ.get("MESSAGE") or "",
}
# iOS compat: older callers expect ipa_path
if platform == "ios":
    data["ipa_path"] = artifact_path
else:
    data["ipa_path"] = None

meta_raw = os.environ.get("ARTIFACT_META") or ""
if meta_raw.strip():
    try:
        data["artifact"] = json.loads(meta_raw)
    except json.JSONDecodeError:
        data["artifact"] = meta_raw

print(json.dumps(data, indent=2))
PY
}

ipabox_die() {
  local code="$1"
  local message="$2"
  local platform="${3:-ios}"
  if ipabox_json_enabled; then
    ipabox_result_json false "" "${message}" "${platform}"
  else
    echo "error: ${message}" >&2
  fi
  exit "${code}"
}

ipabox_prepare_storage() {
  mkdir -p "${OSX_STORAGE_PATH}"
  touch "${OSX_STORAGE_PATH}/osx.env"

  if ! command -v qemu-img >/dev/null 2>&1; then
    if [[ ! -f "${OSX_DISK_IMAGE}" ]]; then
      touch "${OSX_DISK_IMAGE}"
    fi
    return
  fi

  if [[ ! -f "${OSX_DISK_IMAGE}" ]] || [[ "$(stat -c '%s' "${OSX_DISK_IMAGE}" 2>/dev/null || echo 0)" -lt 1048576 ]]; then
    echo "Creating 80GB qcow2 disk at ${OSX_DISK_IMAGE}"
    qemu-img create -f qcow2 "${OSX_DISK_IMAGE}" 80G
  fi
}

ipabox_compose() {
  cd "${REPO_ROOT}/docker"
  local -a args=(--env-file "${REPO_ROOT}/.env" -f docker-compose.yml)
  if has_kvm; then
    args+=(-f docker-compose.kvm.yml)
  fi
  export OSX_STORAGE_PATH OSX_DISK_IMAGE
  docker compose "${args[@]}" "$@"
}
