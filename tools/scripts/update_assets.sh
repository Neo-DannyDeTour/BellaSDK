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

MODE="stubs"
LFS_ONLY=0
ARGS=("$@")
i=0
while [ "${i}" -lt "${#ARGS[@]}" ]; do
  arg="${ARGS[${i}]}"
  case "${arg}" in
    --mode)
      if [ $((i + 1)) -lt "${#ARGS[@]}" ]; then
        MODE="${ARGS[$((i + 1))]}"
        i=$((i + 1))
      fi
      ;;
    --mode=*)
      MODE="${arg#--mode=}"
      ;;
    --lfs-only)
      LFS_ONLY=1
      ;;
  esac
  i=$((i + 1))
done

set +e
"${PYTHON_BIN}" "${REPO_ROOT}/tools/scripts/setup_assets.py" "$@"
EXIT_CODE=$?
set -e

if [ "${EXIT_CODE}" -ne 0 ]; then
  echo "ERROR: Asset setup failed with exit code ${EXIT_CODE}." >&2
  exit "${EXIT_CODE}"
fi

echo ""
case "${MODE}" in
  stubs)
    echo "Asset setup complete (stubs mode)."
    ;;
  reset)
    echo "Asset reset complete."
    ;;
  full)
    if [ "${LFS_ONLY}" -eq 1 ]; then
      echo "Git LFS asset sync complete (LFS-only mode)."
    else
      echo "Full asset setup complete."
    fi
    ;;
  *)
    echo "Asset setup complete."
    ;;
esac
