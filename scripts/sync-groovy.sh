#!/usr/bin/env bash
# Deprecated: use sync-app.sh. Kept as a thin wrapper for external callers.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec bash "${SCRIPT_DIR}/sync-app.sh"
