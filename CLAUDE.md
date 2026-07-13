# agents_llama workspace

Dart/Flutter workspace bridging llama.cpp to two surfaces:

- `packages/agents_llama` — cross-platform Dart layer (`LlamaRuntime` /
  `LlamaSession` abstraction). On web it drives the page-provided
  `@wllama/wllama` JS and ships the matching `wllama.wasm` as a Flutter asset.
- `packages/llama_flutter` — iOS/macOS plugin wrapping a vendored
  `llama.xcframework` through a Pigeon bridge (`pigeons/messages.dart`;
  regenerate with `dart run pigeon --input pigeons/messages.dart`).

## Dependency pins — single source of truth

All third-party binary pins live in **`tool/versions.env`** and nowhere else:

| key | meaning |
|---|---|
| `LLAMA_CPP_TAG` | ggml-org/llama.cpp release tag providing `llama-<tag>-xcframework.zip` |
| `LLAMA_XCFRAMEWORK_ZIP_SHA256` | sha256 of that zip, recorded at bump time |
| `WLLAMA_VERSION` | `@wllama/wllama` npm version the committed wasm came from |
| `WLLAMA_WASM_NPM_PATH` | wasm member path inside the npm tarball |
| `WLLAMA_WASM_SHA256` | sha256 of the committed `wllama.wasm` asset |

Trust model is TOFU (trust on first use): upstream publishes no checksums, so
`tool/update_deps.sh` records the artifact's sha256 when a pin moves, and
every later fetch verifies against it. The bump itself is protected by human
PR review plus CI building the exact artifact.

llama.cpp and wllama versions may skew freely — wllama embeds its own
llama.cpp build in the wasm, independent of the native xcframework pin.

## How the xcframework gets installed

`packages/llama_flutter/scripts/fetch_llama_xcframework.sh` downloads the
pinned zip from ggml-org/llama.cpp releases, verifies the sha256, and unpacks
to `darwin/Frameworks/llama.xcframework` (gitignored). A marker file
(`.llama.xcframework.sha256`, storing `<tag> <sha>`) makes re-runs no-ops.

The podspec (`darwin/llama_flutter.podspec`) runs this script during podspec
evaluation, so plain `pod install` / `flutter build` works on a fresh checkout.
That hook is podspec-eval-time on purpose: CocoaPods does not run
`prepare_command` for `:path` (development) pods — which is how Flutter
integrates plugins — and `script_phase` runs after `vendored_frameworks`
resolution. Escape hatch: `LLAMA_FLUTTER_SKIP_FETCH=1`.

`scripts/build_llama_xcframework.sh` is a **fallback only** (source build with
mtmd patching for old refs); the normal path is the fetch script.

Future note (SPM): if the plugin migrates to Swift Package Manager, a
`binaryTarget(url:checksum:)` replaces this machinery natively — SPM uses its
own checksum format (`swift package compute-checksum`), so record that
alongside the zip sha at migration time.

## Updating dependencies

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
(for wllama) replaces `packages/agents_llama/lib/assets/wasm/wllama.wasm` —
the wasm is committed so consumers get a working web runtime from `pub get`
alone. If the wasm moves inside the npm tarball, the script self-heals
`WLLAMA_WASM_NPM_PATH` when the new location is unambiguous.

### Reviewing an update PR

1. CI green — especially `build-macos` (compiles LlamaSession.swift and links
   the new framework; undefined-symbol failures mean upstream broke API) and
   the staging-ABI check.
2. Skim the upstream release notes linked in the PR body for breaking-change
   callouts in `llama.h` / `mtmd.h`.
3. CI proves compile + link, **not behavior**. For anything that matters,
   spot-check a real generation:
   `cd packages/llama_flutter/example && flutter test
   integration_test/model_smoke_test.dart -d macos
   --dart-define=MODEL_PATH=/path/to/model.gguf`
4. wllama bumps: the committed wasm must stay 3.x — the web runtime
   (`llama_runtime_web.dart`) assumes wllama 3.x single-wasm semantics. A 4.x
   major bump needs a manual look at the wllama changelog first.

## Staging ABI (LlamaExtShim)

`darwin/Classes/LlamaExtShim.{h,cpp}` re-declare two functions from llama.cpp's
*staging* header `src/llama-ext.h` (not shipped in the xcframework headers)
and link them by C++ mangling. They power the MTP speculative-decoding path in
`LlamaSession.swift`. Staging means upstream may change them at any time.

`tool/check_llama_ext_abi.sh [<tag>]` fetches `src/llama-ext.h` at the tag and
compares the two declarations against canonical signatures embedded in the
script. It runs in CI on every PR (against the pinned tag) and inside
`update_deps.sh` (against the candidate tag; a failure still opens the PR so
the break is visible, and CI keeps it red).

When it fails, update **together**:

1. the re-declared prototypes in `LlamaExtShim.cpp` (and, if the C surface
   changes, `LlamaExtShim.h`),
2. the call sites in `LlamaSession.swift` (search `llama_ext_`),
3. the canonical signature strings in `tool/check_llama_ext_abi.sh`.

The `build-macos` CI job is the link-time backstop: if the mangled symbols
drift, the example app fails to link.

## CI map (`.github/workflows/ci.yml`)

- `test` (ubuntu): staging-ABI check, wasm-sha-vs-manifest check, analyze +
  test both packages, chrome smoke test (asset path), Pigeon drift check.
  Byte-level wasm sanity lives in `packages/agents_llama/test/wasm_asset_test.dart`
  (VM — `flutter test --platform chrome` cannot load assets).
- `build-macos` (macos): fetch pinned framework, `flutter build macos --debug`
  of `packages/llama_flutter/example` (kept out of the pub workspace, as is
  standard for plugin examples).

Historical: releases tagged `llama-flutter-v*` on this repo hosted self-built
frameworks for the pre-manifest fetch flow; they are frozen, not produced
anymore.
