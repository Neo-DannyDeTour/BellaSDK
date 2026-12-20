#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
REQ_FILE="${REPO_ROOT}/requirements-lint.txt"

if [[ ! -f "${REQ_FILE}" ]]; then
    echo "Error: ${REQ_FILE} not found." >&2
    exit 1
fi

PINNED_VERSION="$(
    tr -d '\r' < "${REQ_FILE}" \
        | sed -E 's/[[:space:]]*#.*$//' \
        | grep -E '^[[:space:]]*gdtoolkit==' \
        | head -n 1 \
        | sed -E 's/^[[:space:]]*gdtoolkit==([^[:space:]]+)[[:space:]]*$/\1/'
)"

if [[ -z "${PINNED_VERSION}" ]]; then
    echo "Error: Could not find a pinned 'gdtoolkit==<version>' entry in ${REQ_FILE}." >&2
    exit 1
fi

check_tool() {
    local tool="$1"
    if ! command -v "${tool}" >/dev/null 2>&1; then
        echo "Error: '${tool}' is not installed or not on PATH." >&2
        echo "Install the pinned lint tools with: pip install -r requirements-lint.txt" >&2
        echo "See AGENTS.md for full local setup instructions." >&2
        exit 1
    fi

    local installed_version
    installed_version="$("${tool}" --version 2>&1 | tr -d '\r' | awk '{print $NF}')"
    if [[ "${installed_version}" != "${PINNED_VERSION}" ]]; then
        echo "Error: '${tool}' version mismatch (found '${installed_version}', expected '${PINNED_VERSION}' from requirements-lint.txt)." >&2
        echo "Align your environment with: pip install -r requirements-lint.txt" >&2
        echo "See AGENTS.md for full local setup instructions." >&2
        exit 1
    fi
}

check_tool gdformat
check_tool gdlint

cd "${REPO_ROOT}"
gdformat --check .
gdlint .
