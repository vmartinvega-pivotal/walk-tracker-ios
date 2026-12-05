#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

REPO_NAME="$(basename "$REPO_ROOT")"

VERSION="${1:-}"
if [[ -z "$VERSION" && -f "docs/ITERATIONS.md" ]]; then
  VERSION="$(grep -oE 'v[0-9]+' docs/ITERATIONS.md | sort -V | tail -n 1 || true)"
fi
VERSION="${VERSION:-v1}"

OUT_DIR="$(dirname "$REPO_ROOT")"
ZIP_NAME="${REPO_NAME}-${VERSION}.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"

rm -f "$ZIP_PATH"

echo "Empaquetando '${REPO_NAME}' (${VERSION}) en: ${ZIP_PATH}"

zip -rq "$ZIP_PATH" . \
  -x ".git/*" \
  -x ".DS_Store" \
  -x "*/.DS_Store" \
  -x "__pycache__/*" \
  -x "*/__pycache__/*" \
  -x "*.pyc" \
  -x ".venv/*" \
  -x "venv/*" \
  -x "env/*" \
  -x ".pytest_cache/*" \
  -x "*.sqlite" \
  -x "*.sqlite3" \
  -x "*.db" \
  -x "data/*" \
  -x "build/*" \
  -x "DerivedData/*" \
  -x "*.xcodeproj/*" \
  -x "*.xcworkspace/*" \
  -x "*.ipa" \
  -x "*.zip"

echo "Listo: ${ZIP_PATH} ($(du -h "$ZIP_PATH" | cut -f1))"
