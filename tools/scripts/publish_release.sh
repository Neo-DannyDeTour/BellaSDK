#!/bin/bash
set -euo pipefail

WORK_DIR=""
cleanup() {
  if [[ -n "${WORK_DIR}" && -d "${WORK_DIR}" ]]; then
    rm -rf "${WORK_DIR}"
  fi
}
trap cleanup EXIT

DEFAULT_REPO="UnrealDanny/BellaSDK"
GDRIVE_FOLDER="https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"

usage() {
  echo "Usage: $0 <version-tag> [export-dir]" >&2
  echo "  export-dir may also be supplied via the EXPORT_DIR environment variable." >&2
  echo "  RELEASE_REPO may be set to override target repository (default: origin remote or ${DEFAULT_REPO})." >&2
  echo "Example: $0 v1.0.2 ./build" >&2
}

resolve_repo() {
  if [[ -n "${RELEASE_REPO:-}" ]]; then
    printf '%s\n' "${RELEASE_REPO}"
    return 0
  fi

  local remote_url=""
  if remote_url="$(git remote get-url origin 2>/dev/null)"; then
    remote_url="${remote_url%/}"
    remote_url="${remote_url%.git}"
    if [[ "${remote_url}" =~ github\.com[:/]([^/]+/[^/]+)$ ]]; then
      printf '%s\n' "${BASH_REMATCH[1]}"
      return 0
    fi
  fi

  printf '%s\n' "${DEFAULT_REPO}"
}

VERSION="${1:-}"
if [[ -z "${VERSION}" ]]; then
  echo "Error: No version tag provided." >&2
  usage
  exit 1
fi

EXPORT_DIR="${2:-${EXPORT_DIR:-}}"
if [[ -z "${EXPORT_DIR}" ]]; then
  echo "Error: No export directory provided (pass as second argument or set EXPORT_DIR)." >&2
  usage
  exit 1
fi

if [[ ! -d "${EXPORT_DIR}" ]]; then
  echo "Error: Export directory does not exist: ${EXPORT_DIR}" >&2
  exit 1
fi

LINUX_EXPORT_DIR="${EXPORT_DIR}/BellaSDK_Linux"
WINDOWS_EXPORT_DIR="${EXPORT_DIR}/BellaSDK_Windows"

if [[ ! -d "${LINUX_EXPORT_DIR}" ]]; then
  echo "Error: Missing Linux export directory: ${LINUX_EXPORT_DIR}" >&2
  exit 1
fi

if [[ ! -d "${WINDOWS_EXPORT_DIR}" ]]; then
  echo "Error: Missing Windows export directory: ${WINDOWS_EXPORT_DIR}" >&2
  exit 1
fi

REPO="$(resolve_repo)"
WORK_DIR="$(mktemp -d)"

LINUX_ZIP="BellaSDK_Linux_${VERSION}.zip"
WINDOWS_ZIP="BellaSDK_Windows_${VERSION}.zip"
CHECKSUMS_FILE="SHA256SUMS.txt"

echo "Target repository: ${REPO}"
echo "Packaging BellaSDK for Linux..."
(cd "${LINUX_EXPORT_DIR}" && zip -r "${WORK_DIR}/${LINUX_ZIP}" . -q)

echo "Packaging BellaSDK for Windows..."
(cd "${WINDOWS_EXPORT_DIR}" && zip -r "${WORK_DIR}/${WINDOWS_ZIP}" . -q)

echo "Generating SHA-256 checksums (${CHECKSUMS_FILE})..."
(cd "${WORK_DIR}" && sha256sum "${LINUX_ZIP}" "${WINDOWS_ZIP}" > "${CHECKSUMS_FILE}")

echo "Generating changelog and placing Google Drive download at the bottom..."

# 1. Fetch GitHub's auto-generated release notes body
AUTO_NOTES="$(gh api "repos/${REPO}/releases/generate-notes" -f tag_name="${VERSION}" --jq .body 2>/dev/null || echo "")"

# 2. Define the button / banner for the bottom
BOTTOM_BANNER="

---

### 📦 Full Project Download (>4GB)
[![Download from Google Drive](https://img.shields.io/badge/Google_Drive-Download_Full_Project-blue?style=for-the-badge&logo=googledrive&logoColor=white)](${GDRIVE_FOLDER})

> Need the uncompressed project files or daily snapshots? Access the complete assets repository directly via the link above."

# 3. Combine them together
FULL_RELEASE_NOTES="${AUTO_NOTES}${BOTTOM_BANNER}"

echo "Uploading release assets and checksums to GitHub Releases (${REPO})..."
echo "Note: Manual releases include ${CHECKSUMS_FILE} checksums without CI build provenance attestations."
gh release create "${VERSION}" \
  "${WORK_DIR}/${LINUX_ZIP}" \
  "${WORK_DIR}/${WINDOWS_ZIP}" \
  "${WORK_DIR}/${CHECKSUMS_FILE}" \
  --repo "${REPO}" \
  --title "Release ${VERSION}" \
  --notes "${FULL_RELEASE_NOTES}"

echo "Success! ${VERSION} is live on ${REPO} with checksums and the download button at the bottom."
