# agents_llama

Local GGUF inference for the Dart
[`agents`](https://github.com/jamiewest/agents) framework.

This workspace keeps the web and VM implementations cohesive:

- `packages/agents_llama` provides the `ChatClient` adapter, chat formats,
  model abstractions, wllama web runtime, and bundled WASM.
- `packages/llama_flutter` provides the iOS/macOS llama.cpp bridge.

## Development

```sh
flutter pub get
flutter analyze packages/agents_llama
flutter test packages/agents_llama
flutter analyze packages/llama_flutter
```

For sibling development, copy `pubspec_overrides.yaml.example` to
`pubspec_overrides.yaml`. Committed manifests use an immutable Git revision of
the core framework.

## Apple framework

The `llama.xcframework` is intentionally not committed. It is fetched
automatically at `pod install` time from the official
[llama.cpp releases](https://github.com/ggml-org/llama.cpp/releases) and
verified against the checksum pinned in `tool/versions.env`, so a fresh
checkout just builds. To install it manually (or ahead of time):

```sh
packages/llama_flutter/scripts/fetch_llama_xcframework.sh
```

As a fallback (e.g. upstream stops publishing the artifact), maintainers can
build from source with
`packages/llama_flutter/scripts/build_llama_xcframework.sh`.

## Dependency updates

Third-party binary pins (llama.cpp xcframework tag, wllama wasm version) live
in a single manifest: `tool/versions.env`. A weekly GitHub Action
(`.github/workflows/update_deps.yml`) checks upstream, bumps the pins, and
opens a PR gated by CI (including a macOS link test and a staging-ABI check).
Run the same bump locally with `tool/update_deps.sh`. Details: `CLAUDE.md`.

Note: for the update PR to trigger CI, the repo needs a fine-grained PAT
secret `DEPS_PR_TOKEN` (contents + pull-requests); the default `GITHUB_TOKEN`
creates PRs that do not start workflows.
