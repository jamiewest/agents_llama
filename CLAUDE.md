# local_agents workspace

Dart/Flutter workspace bridging llama.cpp to the agents framework:

- `packages/llama_flutter` — the whole local-inference stack in one
  package, layered as two entrypoints:
  - `package:llama_flutter/bridge.dart` — low-level iOS/macOS plugin
    wrapping a vendored `llama.xcframework` through a Pigeon bridge
    (`pigeons/messages.dart`; regenerate with
    `dart run pigeon --input pigeons/messages.dart`). Kept as a separate
    entrypoint because the bridge and the neutral layer both define a
    `LlamaSession` type.
  - `package:llama_flutter/llama_flutter.dart` — cross-platform neutral
    layer (`LlamaRuntime` / `LlamaSession` abstraction, `ChatClient`
    adapter, chat formats, GGUF reader, model downloader). On web it
    drives the page-provided `@wllama/wllama` JS and ships the matching
    `wllama.wasm` as a Flutter asset. Also contains the orchestration
    layer (`lib/src/orchestration/`): memory-aware orchestration of
    Agents Framework agents over one loaded model.
    `registerAgent(AgentProfile)` builds a real `AIAgent`
    (`ChatClientAgent` with the profile's name/instructions/tools) per
    handle; registry API: `agents`, `agent(id)`, `unregisterAgent(id)`
    (cleans sequence/stash/snapshot). Residency tiers: multi-sequence
    (`sequenceSlots: N`, one llama.cpp KV sequence per agent — free
    switches; disables the drafter), engine-side in-memory stash
    (`stashState`/`restoreStashedState`, RAM-to-RAM swaps), disk
    snapshots (persistence points only), re-prefill (web). Plus
    GGUF-header memory estimation and dynamic context sizing with a pure
    planner (hysteresis + cooldown + pressure fast-path). Design/spec in
    the package's `SPEC.md` and `doc/orchestration.md`.
  Examples: `example/` is the minimal macOS link/smoke app CI builds;
  `example_orchestrator/` demos two agents sharing one Gemma model, with
  real-model smoke tests for both residency modes in its
  `integration_test/`. Both resolve standalone, outside the workspace.
- `packages/agents_router` — higher-level orchestration above
  `llama_flutter`'s orchestrator: backend-independent `RoutedAgentSpec`s placed onto
  `AgentBackend`s (`LlamaBackend` over an orchestrator, `ApiBackend` over
  any `ChatClient` like `OpenAIChatClient`/`GeminiChatClient`,
  `A2ABackend` over `A2AClient`→`A2AAgent`). The default `RoutingPolicy`
  filters by capability set → context window → data locality → budget,
  ranks by spec preference then token cost, probes availability last
  (unavailable candidates fall through at resolve time). Usage metering:
  every backend wraps its chat client in `MeteringChatClient`
  (`wrapClient` seam on `AgentBackend.buildAgent` — mandatory), samples
  land in `UsageLedger`, budgets act on ledger dollars; A2A has no client
  seam so it goes unmetered. Runtime failure = re-`resolve` with the
  failed backend in `exclude` (sessions do not transfer across backends).
  All decisions/usage stream on `AgentsRouter.events`.
- `packages/agents_devui` — in-app Flutter dev UI (the workspace's own
  replacement for the removed Genkit test bed; modeled on Microsoft Agent
  Framework's DevUI — entity gallery, streaming chat, Events/Usage/Tools
  debug panel). `DevHost` is the transport-agnostic contract
  (entities/run-events schema mirrors DevUI's so an HTTP/SSE
  OpenAI-Responses binding can slot in later); v1 binding is
  `InProcessDevHost(AgentsRouter)`; launch with `runDevUi(router: …)`.
  Uses go_router + an `AdaptiveShell` (bottom bar <600dp, rail <1800dp,
  extended rail + capped/text-scaled content on projector-class widths).
  The example app (`example/`, standalone, macOS target 13.3 to match
  llama_flutter) routes three agents across local Gemma + optional
  OpenAI-compatible API via `--dart-define` (MODEL_PATH, OPENAI_BASE_URL,
  OPENAI_MODEL, OPENAI_API_KEY); with no local model the llama backend is
  simply unavailable and routing falls through — useful for demoing
  availability fallback.

## Logging

All packages log through `package:extensions/logging.dart` (the same
`Logger`/`LoggerFactory` the `agents` port uses) — never `print`,
`debugPrint`, or `dart:developer` directly. Convention: public entry-point
classes take an optional `LoggerFactory? loggerFactory`, default to
`NullLoggerFactory.instance`, create loggers named after the type
(`createLogger('LlamaOrchestrator')`), and forward the factory to anything
they construct (orchestrator → chat clients, router backends →
`ChatClientAgent`/`A2AAgent`, runtime → `LlamaFlutter`/`ModelDownloader`).
Hosts opt in with e.g.
`LoggerFactory.create((b) => b..setMinimumLevel(LogLevel.debug)..addDebug())`
(see the example apps); passing nothing keeps every package silent.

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

## Detail docs that load on demand

- xcframework fetch/install mechanics and the LlamaExtShim staging ABI:
  `packages/llama_flutter/CLAUDE.md` (loads when working under that package).
- Dependency-update workflow and the update-PR review checklist: the
  `update-deps` skill (`.claude/skills/update-deps/SKILL.md`).

## CI map (`.github/workflows/ci.yml`)

- `test` (ubuntu): staging-ABI check, wasm-sha-vs-manifest check, analyze +
  test both packages, chrome smoke test (asset path), Pigeon drift check.
  Byte-level wasm sanity lives in `packages/llama_flutter/test/wasm_asset_test.dart`
  (VM — `flutter test --platform chrome` cannot load assets).
- `build-macos` (macos): fetch pinned framework, `flutter build macos --debug`
  of `packages/llama_flutter/example` (kept out of the pub workspace, as is
  standard for plugin examples).

Historical: releases tagged `llama-flutter-v*` on this repo hosted self-built
frameworks for the pre-manifest fetch flow; they are frozen, not produced
anymore.
