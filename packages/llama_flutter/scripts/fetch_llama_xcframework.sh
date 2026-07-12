#!/usr/bin/env bash

set -euo pipefail

RELEASE_TAG="${LLAMA_FLUTTER_RELEASE_TAG:-llama-flutter-v0.1.0}"
BASE_URL="https://github.com/jamiewest/agents_llama/releases/download/${RELEASE_TAG}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$(dirname "$SCRIPT_DIR")"
FRAMEWORKS_DIR="$PACKAGE_DIR/darwin/Frameworks"
DEST="$FRAMEWORKS_DIR/llama.xcframework"
MARKER="$FRAMEWORKS_DIR/.llama.xcframework.sha256"
WORK="$(mktemp -d)"

cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT

curl --fail --location --silent --show-error \
  "$BASE_URL/llama.xcframework.zip.sha256" \
  --output "$WORK/llama.xcframework.zip.sha256"
EXPECTED="$(awk '{print $1}' "$WORK/llama.xcframework.zip.sha256")"

if [ -d "$DEST" ] && [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$EXPECTED" ]; then
  echo "llama.xcframework is already installed and verified"
  exit 0
fi

curl --fail --location --silent --show-error \
  "$BASE_URL/llama.xcframework.zip" \
  --output "$WORK/llama.xcframework.zip"
ACTUAL="$(shasum -a 256 "$WORK/llama.xcframework.zip" | awk '{print $1}')"
if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "llama.xcframework checksum mismatch" >&2
  exit 1
fi

ditto -x -k "$WORK/llama.xcframework.zip" "$WORK/unpacked"
test -d "$WORK/unpacked/llama.xcframework"
mkdir -p "$FRAMEWORKS_DIR"
rm -rf "$DEST"
cp -R "$WORK/unpacked/llama.xcframework" "$DEST"
printf '%s\n' "$EXPECTED" > "$MARKER"
echo "Installed verified llama.xcframework at $DEST"
