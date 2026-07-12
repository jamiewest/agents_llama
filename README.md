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

The generated `llama.xcframework` is intentionally not committed. Install the
checksummed release artifact before an Apple build:

```sh
packages/llama_flutter/scripts/fetch_llama_xcframework.sh
```

Maintainers can build it from the pinned llama.cpp source revision with
`packages/llama_flutter/scripts/build_llama_xcframework.sh`.
