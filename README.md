# local_agents

Local GGUF inference for the Dart
[`agents`](https://github.com/jamiewest/agents) framework.

This workspace keeps the web and VM implementations cohesive:

- `packages/llama_flutter` is the local-inference package: the iOS/macOS
  llama.cpp bridge (`package:llama_flutter/bridge.dart`), the neutral
  `ChatClient` adapter with chat formats, model abstractions, the wllama
  web runtime with bundled WASM, and memory-aware orchestration of
  multiple agents over one loaded local model (KV residency tiers, memory
  budgeting — see the package's `SPEC.md`).
- `packages/agents_router` provides the higher-level orchestration layer:
  backend-independent agent specs routed across local llama.cpp, remote
  OpenAI-compatible/Gemini APIs, and A2A peers by capability set, token
  cost/budget, data locality, and availability.
- `packages/agents_devui` provides an in-app Flutter developer UI (modeled
  on Microsoft Agent Framework's DevUI): agent gallery, streaming chat
  surface, and a debug panel with events, token usage/cost, and tools —
  adaptive from phone to projector. Launch it with
  `runDevUi(router: yourAgentsRouter)`.

## Loading models from Hugging Face

Point a `ModelSpec` at a Hugging Face `resolve` URL
(`huggingFaceModelUri(repo: …, file: …)` builds one) and both runtimes load
it straight from the spec:

- **Web** streams from the URL: wllama's cache for files under 2 GiB, an
  OPFS-cached client-side split above that.
- **Native** downloads to disk first. Construct the runtime with a cache
  directory — `NativeLlamaRuntime(artifactCacheDirectory: dir)` — and
  `loadModel(spec)` downloads the model (plus any mmproj/draft artifacts)
  with progress, resume of interrupted transfers, and an atomic finalize.
  Gated repos take a token: `ModelDownloader(authToken: …)`. Hosts that
  manage downloads themselves keep passing `localPath` as before.

## Chat formats for new models

`resolveChatFormat(name)` maps a configured format name to its
implementation; `registerChatFormat(name, format)` adds or overrides a
family at startup without modifying this package. To follow whatever model
file is actually loaded, read the GGUF's own metadata:
`detectChatFormatNameForGguf(headerBytes)` inspects
`tokenizer.chat_template` and `general.architecture` and returns a registry
name, which `LlamaChatClient.formatResolver` can apply per request.

## Development

```sh
flutter pub get
flutter analyze packages/llama_flutter
flutter test packages/llama_flutter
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
