#!/usr/bin/env bash
#
# Verifies that the llama.cpp *staging* API signatures re-declared in
# packages/llama_flutter/darwin/Classes/LlamaExtShim.cpp still match
# src/llama-ext.h at the given llama.cpp tag (default: the pin in
# tool/versions.env). The shim links those symbols by C++ mangling, so any
# signature drift breaks the MTP speculative-decoding path at link or run
# time. See CLAUDE.md § Staging ABI.
#
# usage: check_llama_ext_abi.sh [<tag>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=versions.env
source "$REPO_ROOT/tool/versions.env"
TAG="${1:-$LLAMA_CPP_TAG}"

URL="https://raw.githubusercontent.com/ggml-org/llama.cpp/${TAG}/src/llama-ext.h"
HEADER="$(mktemp)"
trap 'rm -f "$HEADER"' EXIT

if ! curl --fail --location --silent --show-error "$URL" --output "$HEADER"; then
  echo "FAIL: src/llama-ext.h does not exist at llama.cpp $TAG." >&2
  echo "The MTP staging API was removed or moved. LlamaExtShim.{h,cpp} and its" >&2
  echo "call sites in LlamaSession.swift need manual porting. See CLAUDE.md § Staging ABI." >&2
  exit 1
fi

python3 - "$HEADER" "$TAG" <<'PY'
import re
import sys

# Canonical signatures mirrored from LlamaExtShim.cpp (the re-declared
# prototypes). Update BOTH places together when the staging ABI moves.
EXPECTED = {
    "llama_set_embeddings_nextn":
        "void llama_set_embeddings_nextn(struct llama_context*,bool,bool)",
    "llama_get_embeddings_nextn_ith":
        "float* llama_get_embeddings_nextn_ith(struct llama_context*,int32_t)",
}

source = open(sys.argv[1]).read()
tag = sys.argv[2]

# Strip comments.
source = re.sub(r"/\*.*?\*/", " ", source, flags=re.S)
source = re.sub(r"//[^\n]*", " ", source)


def normalize(decl: str) -> str:
    decl = decl.replace("LLAMA_API", " ")
    ret, _, params = decl.partition("(")
    params = params.rstrip(")")
    # Drop parameter names: keep everything up to and including the last '*',
    # otherwise everything up to the last space (the name).
    norm_params = []
    for p in params.split(","):
        p = " ".join(p.split())
        if not p:
            continue
        if "*" in p:
            p = p[: p.rindex("*") + 1]
        elif " " in p:
            p = p[: p.rindex(" ")]
        norm_params.append(p.replace(" *", "*").replace("* ", "*").strip())
    ret = re.sub(r"\s*\*\s*", "* ", " ".join(ret.split()))
    return f"{ret}({','.join(norm_params)})"


failed = False
for name, expected in EXPECTED.items():
    m = re.search(rf"([A-Za-z_][\w \t*]*?\b{name}\s*\([^;]*?\))\s*;", source)
    if not m:
        print(f"FAIL: {name} not declared in src/llama-ext.h at {tag}", file=sys.stderr)
        failed = True
        continue
    found = normalize(m.group(1))
    if found != expected:
        print(f"FAIL: staging ABI changed for {name} at {tag}", file=sys.stderr)
        print(f"  expected: {expected}", file=sys.stderr)
        print(f"  found:    {found}", file=sys.stderr)
        failed = True

if failed:
    print(
        "Update the prototypes in LlamaExtShim.cpp, re-audit the call sites in\n"
        "LlamaSession.swift, then update the canonical signatures in\n"
        "tool/check_llama_ext_abi.sh. See CLAUDE.md § Staging ABI.",
        file=sys.stderr,
    )
    sys.exit(1)

print(f"OK: llama-ext.h staging ABI matches LlamaExtShim at {tag}")
PY
