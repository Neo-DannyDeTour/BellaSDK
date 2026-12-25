#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

cd "${REPO_ROOT}"

PYTHON_BIN="python3"
if ! command -v "${PYTHON_BIN}" >/dev/null 2>&1; then
  if command -v python >/dev/null 2>&1; then
    PYTHON_BIN="python"
  else
    echo "ERROR: Python 3 is required to run BellaSDK asset setup." >&2
    exit 1
  fi
fi

"${PYTHON_BIN}" "${REPO_ROOT}/tools/scripts/setup_assets.py" "$@"

echo ""
echo "Asset setup complete!"
