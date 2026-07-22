---
name: update-deps
description: Run or review a llama.cpp/wllama dependency bump — update_deps.sh usage, the deps/auto-update PR flow, and the update-PR review checklist (struct-growth gotcha, smoke test, wllama 3.x constraint).
---

# Updating dependencies

Weekly: `.github/workflows/update_deps.yml` runs `tool/update_deps.sh` and
opens/updates a PR on branch `deps/auto-update` (needs repo secret
`DEPS_PR_TOKEN`, a fine-grained PAT with contents + pull-requests, for CI to
run on the PR). On demand: dispatch the workflow (optional `llama_tag` input)
or run locally:

```sh
tool/update_deps.sh [--llama-only|--wllama-only] [--install] [--summary out.md]
```

The script takes the latest llama.cpp release tag and wllama npm version,
downloads the artifacts, sanity-checks them, rewrites `tool/versions.env`, and
(for wllama) replaces `packages/llama_flutter/lib/assets/wasm/wllama.wasm` —
the wasm is committed so consumers get a working web runtime from `pub get`
alone. If the wasm moves inside the npm tarball, the script self-heals
`WLLAMA_WASM_NPM_PATH` when the new location is unambiguous.

## Reviewing an update PR

1. CI green — especially `build-macos` (compiles LlamaSession.swift and links
   the new framework; undefined-symbol failures mean upstream broke API) and
   the staging-ABI check.
2. Skim the upstream release notes linked in the PR body for breaking-change
   callouts in `llama.h` / `mtmd.h`.
3. CI proves compile + link, **not behavior**. Watch for upstream *struct
   growth* in public headers: new fields (e.g. `mtmd_input_text.text_len`,
   added ~b10069) compile fine against Swift's zero-initialized structs but
   silently change behavior — that one made every image turn fail with
   `mtmd_tokenize status 2` until the field was populated. Diff the structs
   `LlamaSession.swift` populates when bumping. For anything that matters,
   spot-check a real generation:
   `cd packages/llama_flutter/example && flutter test
   integration_test/model_smoke_test.dart -d macos
   --dart-define=MODEL_PATH=/path/to/model.gguf`
4. wllama bumps: the committed wasm must stay 3.x — the web runtime
   (`llama_runtime_web.dart`) assumes wllama 3.x single-wasm semantics. A 4.x
   major bump needs a manual look at the wllama changelog first.

Related: the staging-ABI shim (`LlamaExtShim`) details live in
`packages/llama_flutter/CLAUDE.md`.
