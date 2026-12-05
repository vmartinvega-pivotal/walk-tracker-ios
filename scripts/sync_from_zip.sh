#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_REPO="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ $# -lt 1 ]; then
  echo "Uso: $0 <ruta_al_zip> [ruta_repositorio_destino] [--commit "mensaje"] [--push]"
  exit 1
fi

ZIP_PATH="$1"
shift

TARGET_REPO="$DEFAULT_REPO"
if [ $# -gt 0 ] && [[ ! "$1" =~ ^-- ]]; then
  TARGET_REPO="$1"
  shift
fi

DO_COMMIT=0
COMMIT_MSG="chore: sync walk-tracker-ios from zip"
DO_PUSH=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --commit)
      DO_COMMIT=1
      COMMIT_MSG="${2:-$COMMIT_MSG}"
      shift 2
      ;;
    --push)
      DO_PUSH=1
      shift
      ;;
    *)
      echo "Opción desconocida: $1"
      exit 1
      ;;
  esac
done

if [ ! -f "$ZIP_PATH" ]; then
  echo "❌ No se encuentra el archivo ZIP: $ZIP_PATH"
  exit 1
fi

mkdir -p "$TARGET_REPO"
TMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TMP_EXTRACT"' EXIT

unzip -q "$ZIP_PATH" -d "$TMP_EXTRACT"

SRC_ROOT="$TMP_EXTRACT"
SUBENTRIES=("$TMP_EXTRACT"/*)
if [ "${#SUBENTRIES[@]}" -eq 1 ] && [ -d "${SUBENTRIES[0]}" ]; then
  SRC_ROOT="${SUBENTRIES[0]}"
fi

rsync -av --delete \
  --exclude '.git/' \
  --exclude '*.xcodeproj/' \
  --exclude '*.ipa' \
  --exclude '.env' \
  "$SRC_ROOT/" "$TARGET_REPO/"

chmod +x "$TARGET_REPO/scripts/sync_from_zip.sh"
if [ -f "$TARGET_REPO/scripts/pack_zip.sh" ]; then
  chmod +x "$TARGET_REPO/scripts/pack_zip.sh"
fi

cd "$TARGET_REPO"
if [ -d ".git" ]; then
  git status -s
  if [ "$DO_COMMIT" -eq 1 ]; then
    git add -A
    git commit -m "$COMMIT_MSG"
  fi
  if [ "$DO_PUSH" -eq 1 ]; then
    git push
  fi
fi
