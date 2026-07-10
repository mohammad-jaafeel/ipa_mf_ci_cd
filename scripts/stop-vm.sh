#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
load_env

cd "${REPO_ROOT}/docker"

compose_args=(--env-file "${REPO_ROOT}/.env" -f docker-compose.yml)
if has_kvm; then
  compose_args+=(-f docker-compose.kvm.yml)
fi

docker compose "${compose_args[@]}" down
echo "macOS guest stopped."
