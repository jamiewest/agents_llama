# llama_orchestrator_example

Two purpose-specific agents — a database engineer and a haiku poet — built
as real Agents Framework `AIAgent`s and sharing one llama.cpp model
through `LlamaOrchestrator`. The event log at the bottom shows residency,
stash, restore, context resizes, and memory-critical warnings live; the
context size is chosen from the machine's actual memory at load time.

## Model discovery

On launch the model field pre-fills from, in order:

1. `--dart-define=MODEL_PATH=...`
2. the first model `.gguf` in `--dart-define=ASSETS_DIR=...`
3. the first model `.gguf` in `<repo>/assets/`
   (`~/Developer/agents_llama/assets`)

For a local model, sibling artifacts in the same directory are wired in
automatically:

- `mmproj*.gguf` — vision projector (image input)
- `mtp*.gguf` / `*assistant*` / `*draft*` — MTP speculative drafter

## Two residency modes (toggle in the UI, applies on Load)

- **Toggle off (default):** one live KV sequence per agent
  (`sequenceSlots: 2`) — switching agents costs nothing. llama.cpp drops
  the drafter in this mode.
- **Toggle on:** single sequence + the MTP drafter — speculative decoding
  for faster tokens; agent switches swap KV state through the RAM stash.

## Run

```sh
flutter run -d macos
```

(App Sandbox is disabled in the example entitlements so the app can read
model files from anywhere.)

## Smoke test (real model)

```sh
flutter test integration_test/orchestrator_smoke_test.dart -d macos \
  --dart-define=MODEL_PATH=/absolute/path/to/model.gguf \
  --dart-define=DRAFT_PATH=/absolute/path/to/mtp.gguf \
  --dart-define=MMPROJ_PATH=/absolute/path/to/mmproj.gguf
```

Covers both modes: multi-sequence residency with LRU eviction through the
stash, and single-slot stash swaps (speculative when DRAFT_PATH is given).
