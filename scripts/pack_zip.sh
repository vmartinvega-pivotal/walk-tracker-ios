#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

REPO_NAME="$(basename "$REPO_ROOT")"

RELEASE_VERSION="$(sed -nE 's/^[[:space:]]*CURRENT_PROJECT_VERSION: "([0-9]+)"$/v\1/p' project.yml)"
VERSION="${1:-$RELEASE_VERSION}"
if [[ ! "$VERSION" =~ ^v[0-9]+$ || "$VERSION" != "$RELEASE_VERSION" ]]; then
  echo "El ZIP debe coincidir con la versión interna: $RELEASE_VERSION" >&2
  exit 1
fi

OUT_DIR="$(dirname "$REPO_ROOT")"
ZIP_NAME="${REPO_NAME}-${VERSION}.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"

rm -f "$ZIP_PATH"

echo "Empaquetando '${REPO_NAME}' (${VERSION}) en: ${ZIP_PATH}"

zip -rq "$ZIP_PATH" . \
  -x ".env" \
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
