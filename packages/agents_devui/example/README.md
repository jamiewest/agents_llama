# agents_devui_example

Agents DevUI over an `AgentsRouter` that mixes a local Gemma model
(via `llama_orchestrator`) with an optional OpenAI-compatible API backend.

## Running with real local inference

With no configuration, the app discovers the first non-projector,
non-drafter `.gguf` in this repo's `assets/` directory (a sibling
`mmproj*.gguf` is picked up automatically to enable vision) and loads it
with three sequence slots — one per demo agent:

```sh
flutter run -d macos
```

Overrides:

```sh
# Explicit model file
flutter run -d macos --dart-define=MODEL_PATH=/path/to/model.gguf

# Different assets directory to probe
flutter run -d macos --dart-define=ASSETS_DIR=/path/to/ggufs

# Add an OpenAI-compatible backend (LM Studio, llama-server, OpenAI)
flutter run -d macos \
  --dart-define=OPENAI_BASE_URL=http://localhost:1234/v1 \
  --dart-define=OPENAI_MODEL=gemma-4 \
  --dart-define=OPENAI_API_KEY=lm-studio
```

With neither a model nor an API configured the UI still launches; the
router reports every candidate rejection in the Insights log — useful for
demoing availability fallback.

The macOS runner is **unsandboxed** (see `macos/Runner/*.entitlements`) so
it can read model files from anywhere on disk, matching the
`llama_orchestrator` example.
