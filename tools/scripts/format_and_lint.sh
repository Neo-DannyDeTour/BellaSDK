#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
REQ_FILE="${REPO_ROOT}/requirements-lint.txt"

if [[ ! -f "${REQ_FILE}" ]]; then
    echo "Error: ${REQ_FILE} not found." >&2
    exit 1
fi

get_pinned_version() {
    local pkg="$1"
    local version
    version="$(
        tr -d '\r' < "${REQ_FILE}" \
            | sed -E 's/[[:space:]]*#.*$//' \
            | grep -E "^[[:space:]]*${pkg}==" \
            | head -n 1 \
            | sed -E "s/^[[:space:]]*${pkg}==([^[:space:]]+)[[:space:]]*$/\1/"
    )"
    if [[ -z "${version}" ]]; then
        echo "Error: Could not find a pinned '${pkg}==<version>' entry in ${REQ_FILE}." >&2
        exit 1
    fi
    printf '%s\n' "${version}"
}

GDTOOLKIT_PINNED_VERSION="$(get_pinned_version gdtoolkit)"
RUFF_PINNED_VERSION="$(get_pinned_version ruff)"

check_tool() {
    local tool="$1"
    local expected_version="$2"
    if ! command -v "${tool}" >/dev/null 2>&1; then
        echo "Error: '${tool}' is not installed or not on PATH." >&2
        echo "Install the pinned lint tools with: pip install -r requirements-lint.txt" >&2
        echo "See AGENTS.md for full local setup instructions." >&2
        exit 1
    fi

    local installed_version
    installed_version="$("${tool}" --version 2>&1 | tr -d '\r' | awk '{print $NF}')"
    if [[ "${installed_version}" != "${expected_version}" ]]; then
        echo "Error: '${tool}' version mismatch (found '${installed_version}', expected '${expected_version}' from requirements-lint.txt)." >&2
        echo "Align your environment with: pip install -r requirements-lint.txt" >&2
        echo "See AGENTS.md for full local setup instructions." >&2
        exit 1
    fi
}

check_tool gdformat "${GDTOOLKIT_PINNED_VERSION}"
check_tool gdlint "${GDTOOLKIT_PINNED_VERSION}"
check_tool ruff "${RUFF_PINNED_VERSION}"

cd "${REPO_ROOT}"
gdformat --check .
gdlint .
python3 tools/scripts/check_typed_call_deferred.py
ruff check --select E4,E7,E9,F .github/scripts tools/scripts test
