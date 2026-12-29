#!/bin/bash
set -euo pipefail

WORK_DIR=""
cleanup() {
  if [[ -n "${WORK_DIR}" && -d "${WORK_DIR}" ]]; then
    rm -rf "${WORK_DIR}"
  fi
}
trap cleanup EXIT

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_REPO="Neo-DannyDeTour/BellaSDK"
GDRIVE_FOLDER="https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"

PUBLISH_IMMEDIATELY=false
SKIP_GATE=false
COMMIT_REF=""
POSITIONAL_ARGS=()

usage() {
  echo "Usage: $0 [options] <version-tag> [export-dir]" >&2
  echo "  Options:" >&2
  echo "    --publish         Publish immediately instead of creating a draft release." >&2
  echo "    --commit <ref>    Git commit/tag ref to verify (default: <version-tag> if present locally, else HEAD)." >&2
  echo "    --skip-gate       Skip origin/main ancestry and required CI check verification." >&2
  echo "    -h, --help        Show this help message." >&2
  echo "  export-dir may also be supplied via the EXPORT_DIR environment variable." >&2
  echo "  RELEASE_REPO may be set to override target repository (default: origin remote or ${DEFAULT_REPO})." >&2
  echo "Example: $0 v1.0.2 ./build" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --publish)
      PUBLISH_IMMEDIATELY=true
      shift
      ;;
    --skip-gate)
      SKIP_GATE=true
      shift
      ;;
    --commit)
      if [[ $# -lt 2 || -z "${2}" ]]; then
        echo "Error: --commit requires a git ref or commit SHA argument." >&2
        usage
        exit 1
      fi
      COMMIT_REF="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        POSITIONAL_ARGS+=("$1")
        shift
      done
      ;;
    -*)
      echo "Error: Unknown option: $1" >&2
      usage
      exit 1
      ;;
    *)
      POSITIONAL_ARGS+=("$1")
      shift
      ;;
  esac
done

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

VERSION="${POSITIONAL_ARGS[0]:-}"
if [[ -z "${VERSION}" ]]; then
  echo "Error: No version tag provided." >&2
  usage
  exit 1
fi

EXPORT_DIR="${POSITIONAL_ARGS[1]:-${EXPORT_DIR:-}}"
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

echo "Verifying exported binaries and auditing PCK manifests in ${EXPORT_DIR}..."
python3 "${SCRIPT_DIR}/verify_export_artifacts.py" --release-dir "${EXPORT_DIR}"

REPO="$(resolve_repo)"
WORK_DIR="$(mktemp -d)"
GATE_OUTPUT_FILE="${WORK_DIR}/release_gate.out"

if [[ -z "${COMMIT_REF}" ]]; then
  if git rev-parse --verify "${VERSION}^{commit}" >/dev/null 2>&1; then
    COMMIT_REF="${VERSION}"
  else
    COMMIT_REF="HEAD"
  fi
fi

if [[ "${SKIP_GATE}" == "true" ]]; then
  echo "Warning: Skipping release gate verification (--skip-gate)."
  python3 "${SCRIPT_DIR}/verify_release_gate.py" \
    --tag "${VERSION}" \
    --detect-prerelease-only \
    --github-output "${GATE_OUTPUT_FILE}"
else
  echo "Running release gate verification for ${VERSION} (${COMMIT_REF}) on ${REPO}..."
  python3 "${SCRIPT_DIR}/verify_release_gate.py" \
    --tag "${VERSION}" \
    --commit "${COMMIT_REF}" \
    --repo "${REPO}" \
    --github-output "${GATE_OUTPUT_FILE}"
fi

IS_PRERELEASE="false"
if [[ -f "${GATE_OUTPUT_FILE}" ]]; then
  IS_PRERELEASE="$(grep -E '^is_prerelease=' "${GATE_OUTPUT_FILE}" | tail -n 1 | cut -d= -f2- || echo "false")"
fi

# Stage prebuilt neural TTS runtime and models into exports when present locally.
if [[ -d "models" ]]; then
  echo "Staging local neural TTS models into export directories..."
  mkdir -p "${LINUX_EXPORT_DIR}/models" "${WINDOWS_EXPORT_DIR}/models"
  cp -rn models/. "${LINUX_EXPORT_DIR}/models/" || true
  cp -rn models/. "${WINDOWS_EXPORT_DIR}/models/" || true
fi
if [[ -d "tools/tts/runtime" ]]; then
  if [[ -f "tools/tts/runtime/bin/sherpa-onnx-offline-tts" ]]; then
    echo "Staging Linux sherpa-onnx-offline-tts runtime..."
    mkdir -p "${LINUX_EXPORT_DIR}/tts/runtime"
    cp -rn tools/tts/runtime/. "${LINUX_EXPORT_DIR}/tts/runtime/" || true
  fi
  if [[ -f "tools/tts/runtime/bin/sherpa-onnx-offline-tts.exe" ]]; then
    echo "Staging Windows sherpa-onnx-offline-tts runtime..."
    mkdir -p "${WINDOWS_EXPORT_DIR}/tts/runtime"
    cp -rn tools/tts/runtime/. "${WINDOWS_EXPORT_DIR}/tts/runtime/" || true
  fi
fi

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

GH_RELEASE_ARGS=(
  --repo "${REPO}"
  --title "Release ${VERSION}"
  --notes "${FULL_RELEASE_NOTES}"
)

if [[ "${PUBLISH_IMMEDIATELY}" != "true" ]]; then
  GH_RELEASE_ARGS+=(--draft)
fi

if [[ "${IS_PRERELEASE}" == "true" ]]; then
  GH_RELEASE_ARGS+=(--prerelease)
fi

echo "Uploading release assets and checksums to GitHub Releases (${REPO})..."
echo "Note: Manual releases include ${CHECKSUMS_FILE} checksums without CI build provenance attestations."
gh release create "${VERSION}" \
  "${WORK_DIR}/${LINUX_ZIP}" \
  "${WORK_DIR}/${WINDOWS_ZIP}" \
  "${WORK_DIR}/${CHECKSUMS_FILE}" \
  "${GH_RELEASE_ARGS[@]}"

if [[ "${PUBLISH_IMMEDIATELY}" == "true" ]]; then
  echo "Success! ${VERSION} is live on ${REPO} (prerelease=${IS_PRERELEASE}) with checksums and the download button at the bottom."
else
  echo "Success! Draft release ${VERSION} created on ${REPO} (prerelease=${IS_PRERELEASE}). Review and publish it in GitHub Releases."
fi
