#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${BELLASDK_ROOT:-$(cd "${SCRIPT_DIR}/../.." && pwd)}"
BUILD_DIR="${BELLASDK_BUILD_DIR:-${REPO_ROOT}/builds}"
VERSION=""

usage() {
  cat << 'EOF'
Usage: ./tools/scripts/publish_release.sh <version-tag> [--build-dir <path>]

Options:
  --build-dir <path>   Directory containing BellaSDK_Linux/ and BellaSDK_Windows/
                       (overrides BELLASDK_BUILD_DIR; defaults to <repo_root>/builds).
  -h, --help           Show this help message and exit.

Example:
  ./tools/scripts/publish_release.sh v1.0.2 --build-dir ./builds
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --build-dir)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        echo "Error: --build-dir requires a path argument." >&2
        usage >&2
        exit 1
      fi
      BUILD_DIR="$2"
      shift 2
      ;;
    --build-dir=*)
      BUILD_DIR="${1#*=}"
      if [ -z "$BUILD_DIR" ]; then
        echo "Error: --build-dir requires a non-empty path." >&2
        usage >&2
        exit 1
      fi
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Error: Unknown option '$1'." >&2
      usage >&2
      exit 1
      ;;
    *)
      if [ -n "$VERSION" ]; then
        echo "Error: Unexpected extra argument '$1'." >&2
        usage >&2
        exit 1
      fi
      VERSION="$1"
      shift
      ;;
  esac
done

# Ensure a version tag is provided when running the script
if [ -z "$VERSION" ]; then
  echo "Error: No version tag provided." >&2
  usage >&2
  exit 1
fi

REPO="Neo-DannyDeTour/BellaSDK"
GDRIVE_FOLDER="https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link"

if [ ! -d "$BUILD_DIR" ]; then
  echo "Error: Build directory not found: '$BUILD_DIR'." >&2
  echo "Pass --build-dir <path> or set BELLASDK_BUILD_DIR to the folder containing BellaSDK_Linux/ and BellaSDK_Windows/." >&2
  exit 1
fi

MISSING_FOLDERS=()
if [ ! -d "${BUILD_DIR}/BellaSDK_Linux" ]; then
  MISSING_FOLDERS+=("${BUILD_DIR}/BellaSDK_Linux")
fi
if [ ! -d "${BUILD_DIR}/BellaSDK_Windows" ]; then
  MISSING_FOLDERS+=("${BUILD_DIR}/BellaSDK_Windows")
fi

if [ "${#MISSING_FOLDERS[@]}" -gt 0 ]; then
  echo "Error: Missing required exported build folder(s):" >&2
  for folder in "${MISSING_FOLDERS[@]}"; do
    echo "  - ${folder}" >&2
  done
  echo "Export both Linux and Windows builds into '${BUILD_DIR}', or pass --build-dir <path> / set BELLASDK_BUILD_DIR." >&2
  exit 1
fi

cd "$BUILD_DIR"

echo "Packaging BellaSDK for Linux from '${BUILD_DIR}/BellaSDK_Linux'..."
zip -r "BellaSDK_Linux_${VERSION}.zip" BellaSDK_Linux/ -q

echo "Packaging BellaSDK for Windows from '${BUILD_DIR}/BellaSDK_Windows'..."
zip -r "BellaSDK_Windows_${VERSION}.zip" BellaSDK_Windows/ -q

echo "Generating changelog and placing Google Drive download at the bottom..."

# 1. Fetch GitHub's auto-generated release notes body
AUTO_NOTES=$(gh api "repos/${REPO}/releases/generate-notes" -f tag_name="$VERSION" --jq .body 2>/dev/null || echo "")

# 2. Define the button / banner for the bottom
BOTTOM_BANNER="

---

### 📦 Full Project Download (>4GB)
[![Download from Google Drive](https://img.shields.io/badge/Google_Drive-Download_Full_Project-blue?style=for-the-badge&logo=googledrive&logoColor=white)](${GDRIVE_FOLDER})

> Need the uncompressed project files or daily snapshots? Access the complete assets repository directly via the link above."

# 3. Combine them together
FULL_RELEASE_NOTES="${AUTO_NOTES}${BOTTOM_BANNER}"

echo "Uploading to GitHub Releases..."
gh release create "$VERSION" "BellaSDK_Linux_${VERSION}.zip" "BellaSDK_Windows_${VERSION}.zip" \
  --repo "$REPO" \
  --title "Release $VERSION" \
  --notes "$FULL_RELEASE_NOTES"

echo "Cleaning up local zip archives..."
rm "BellaSDK_Linux_${VERSION}.zip" "BellaSDK_Windows_${VERSION}.zip"

echo "Success! $VERSION is live with the download button at the bottom."
