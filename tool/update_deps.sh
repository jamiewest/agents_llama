#!/usr/bin/env bash
#
# Bumps the third-party binary pins in tool/versions.env to the latest
# upstream releases:
#   - llama.cpp Apple xcframework (ggml-org/llama.cpp GitHub releases)
#   - wllama wasm (@wllama/wllama on npm; the wasm is committed as a Flutter
#     asset, so a bump also rewrites packages/llama_flutter/lib/assets/wasm/)
#
# Run locally or from .github/workflows/update_deps.yml — same behavior.
# Whether anything changed is left to `git diff`; the script exits nonzero
# only on operational errors. See CLAUDE.md for the full update procedure.
#
# usage: update_deps.sh [--llama-only|--wllama-only] [--summary <path>] [--install]
#
#   --summary <path>  write a markdown summary (used as the update PR body)
#   --install         also install the new xcframework into darwin/Frameworks
#   LLAMA_CPP_TAG_OVERRIDE=<tag>  pin a specific llama.cpp tag instead of latest

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MANIFEST="$REPO_ROOT/tool/versions.env"
WASM_ASSET="$REPO_ROOT/packages/llama_flutter/lib/assets/wasm/wllama.wasm"

DO_LLAMA=1
DO_WLLAMA=1
SUMMARY_PATH=""
DO_INSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --llama-only) DO_WLLAMA=0 ;;
    --wllama-only) DO_LLAMA=0 ;;
    --summary) SUMMARY_PATH="$2"; shift ;;
    --install) DO_INSTALL=1 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

# shellcheck source=versions.env
source "$MANIFEST"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# set_manifest_value KEY VALUE — rewrite one pin in place, preserving comments.
set_manifest_value() {
  python3 - "$MANIFEST" "$1" "$2" <<'PY'
import re
import sys

path, key, value = sys.argv[1:4]
text = open(path).read()
new, count = re.subn(
    rf'^{re.escape(key)}=".*"$', f'{key}="{value}"', text, flags=re.M
)
if count != 1:
    sys.exit(f"expected exactly one {key}= line in {path}, found {count}")
open(path, "w").write(new)
PY
}

SUMMARY_ROWS=()
ABI_RESULT=""

# --- llama.cpp -------------------------------------------------------------

if [ "$DO_LLAMA" = 1 ]; then
  if [ -n "${LLAMA_CPP_TAG_OVERRIDE:-}" ]; then
    LATEST_LLAMA="$LLAMA_CPP_TAG_OVERRIDE"
  else
    LATEST_LLAMA="$(curl -fsSL https://api.github.com/repos/ggml-org/llama.cpp/releases/latest \
      | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')"
  fi

  if [ "$LATEST_LLAMA" = "$LLAMA_CPP_TAG" ]; then
    echo "llama.cpp: $LLAMA_CPP_TAG is up to date"
  else
    echo "llama.cpp: $LLAMA_CPP_TAG -> $LATEST_LLAMA"

    if ABI_OUTPUT="$("$SCRIPT_DIR/check_llama_ext_abi.sh" "$LATEST_LLAMA" 2>&1)"; then
      ABI_RESULT="✅ ${ABI_OUTPUT}"
    else
      # Keep going so the update PR exists and shows WHY it is red; the same
      # check runs in CI against the new pin and keeps the PR unmergeable.
      ABI_RESULT="❌ **Staging ABI check failed** — LlamaExtShim must be ported before merging:
\`\`\`
${ABI_OUTPUT}
\`\`\`"
      echo "$ABI_OUTPUT" >&2
      echo "WARNING: continuing so the update PR surfaces the ABI break." >&2
    fi

    ZIP_URL="https://github.com/ggml-org/llama.cpp/releases/download/${LATEST_LLAMA}/llama-${LATEST_LLAMA}-xcframework.zip"
    echo "Downloading $ZIP_URL"
    curl -fSL --silent --show-error "$ZIP_URL" --output "$WORK/xcframework.zip"

    # (plain grep, not -q: early exit + pipefail would misreport unzip's SIGPIPE)
    if ! unzip -l "$WORK/xcframework.zip" | grep 'llama\.xcframework/' >/dev/null; then
      echo "Release asset for $LATEST_LLAMA does not contain llama.xcframework —" >&2
      echo "upstream packaging changed; update fetch_llama_xcframework.sh and this script." >&2
      exit 1
    fi
    NEW_ZIP_SHA="$(sha256 "$WORK/xcframework.zip")"

    set_manifest_value LLAMA_CPP_TAG "$LATEST_LLAMA"
    set_manifest_value LLAMA_XCFRAMEWORK_ZIP_SHA256 "$NEW_ZIP_SHA"
    SUMMARY_ROWS+=("| llama.cpp xcframework | \`$LLAMA_CPP_TAG\` | [\`$LATEST_LLAMA\`](https://github.com/ggml-org/llama.cpp/releases/tag/$LATEST_LLAMA) | \`$NEW_ZIP_SHA\` |")

    if [ "$DO_INSTALL" = 1 ]; then
      "$REPO_ROOT/packages/llama_flutter/scripts/fetch_llama_xcframework.sh"
    fi
  fi
fi

# --- wllama ----------------------------------------------------------------

if [ "$DO_WLLAMA" = 1 ]; then
  LATEST_WLLAMA="$(curl -fsSL https://registry.npmjs.org/@wllama/wllama \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["dist-tags"]["latest"])')"

  if [ "$LATEST_WLLAMA" = "$WLLAMA_VERSION" ]; then
    echo "wllama: $WLLAMA_VERSION is up to date"
  else
    echo "wllama: $WLLAMA_VERSION -> $LATEST_WLLAMA"

    TGZ_URL="https://registry.npmjs.org/@wllama/wllama/-/wllama-${LATEST_WLLAMA}.tgz"
    echo "Downloading $TGZ_URL"
    curl -fSL --silent --show-error "$TGZ_URL" --output "$WORK/wllama.tgz"

    WASM_PATH="$WLLAMA_WASM_NPM_PATH"
    if ! tar -xzf "$WORK/wllama.tgz" -C "$WORK" "$WASM_PATH" 2>/dev/null; then
      # The wasm moved inside the package; self-heal if it is unambiguous.
      MATCHES="$(tar -tzf "$WORK/wllama.tgz" | grep '\.wasm$' | grep -v '^package/src/' || true)"
      if [ "$(echo "$MATCHES" | grep -c .)" != 1 ]; then
        echo "Cannot locate a single wasm in the wllama tarball; candidates:" >&2
        tar -tzf "$WORK/wllama.tgz" | grep '\.wasm$' >&2 || echo "(none)" >&2
        exit 1
      fi
      WASM_PATH="$MATCHES"
      echo "wllama wasm moved to $WASM_PATH; updating manifest"
      tar -xzf "$WORK/wllama.tgz" -C "$WORK" "$WASM_PATH"
      set_manifest_value WLLAMA_WASM_NPM_PATH "$WASM_PATH"
    fi

    NEW_WASM="$WORK/$WASM_PATH"
    MAGIC="$(head -c4 "$NEW_WASM" | od -An -tx1 | tr -d ' \n')"
    SIZE="$(wc -c < "$NEW_WASM" | tr -d ' ')"
    if [ "$MAGIC" != "0061736d" ] || [ "$SIZE" -lt $((2 * 1024 * 1024)) ] \
      || [ "$SIZE" -gt $((64 * 1024 * 1024)) ]; then
      echo "Extracted wasm fails sanity checks (magic=$MAGIC size=$SIZE)" >&2
      exit 1
    fi

    cp "$NEW_WASM" "$WASM_ASSET"
    NEW_WASM_SHA="$(sha256 "$WASM_ASSET")"
    set_manifest_value WLLAMA_VERSION "$LATEST_WLLAMA"
    set_manifest_value WLLAMA_WASM_SHA256 "$NEW_WASM_SHA"
    SUMMARY_ROWS+=("| wllama wasm | \`$WLLAMA_VERSION\` | [\`$LATEST_WLLAMA\`](https://github.com/ngxson/wllama/releases/tag/$LATEST_WLLAMA) ([npm](https://www.npmjs.com/package/@wllama/wllama/v/$LATEST_WLLAMA)) | \`$NEW_WASM_SHA\` |")
  fi
fi

# --- summary ---------------------------------------------------------------

if [ -n "$SUMMARY_PATH" ]; then
  {
    echo "Automated dependency bump by \`tool/update_deps.sh\`."
    echo
    if [ ${#SUMMARY_ROWS[@]} -eq 0 ]; then
      echo "All pins already up to date."
    else
      echo "| dependency | old | new | sha256 |"
      echo "|---|---|---|---|"
      printf '%s\n' "${SUMMARY_ROWS[@]}"
    fi
    if [ -n "$ABI_RESULT" ]; then
      echo
      echo "### llama-ext staging ABI"
      echo "$ABI_RESULT"
    fi
    echo
    echo "Review checklist: see CLAUDE.md § Reviewing an update PR."
  } > "$SUMMARY_PATH"
  echo "Summary written to $SUMMARY_PATH"
fi
