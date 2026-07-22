import 'dart:io';

import 'package:agents_llama/agents_llama.dart';
import 'package:extensions/ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:llama_orchestrator/llama_orchestrator.dart';

/// End-to-end smoke tests with a real model, covering both residency
/// modes:
///
/// 1. Multi-sequence: two agents live in their own KV sequences of one
///    context; a third agent forces an LRU eviction through the in-memory
///    stash and back.
/// 2. Single-slot: switching agents round-trips KV state through the
///    engine-side RAM stash.
///
/// Run on a desktop device with a model path baked in:
///
///   flutter test integration_test/orchestrator_smoke_test.dart -d macos \
///     --dart-define=MODEL_PATH=/absolute/path/to/model.gguf
///
/// The default chat format is Gemma; pass a Gemma-family GGUF (or adjust
/// the spec below).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const modelPath = String.fromEnvironment('MODEL_PATH');
  const draftPath = String.fromEnvironment('DRAFT_PATH');
  const mmprojPath = String.fromEnvironment('MMPROJ_PATH');
  final Object skip = modelPath.isEmpty
      ? 'Pass --dart-define=MODEL_PATH=/path/to/model.gguf'
      : false;

  ModelSpec spec() => ModelSpec(
    id: 'smoke-model',
    displayName: 'Smoke model',
    modelUrl: Uri.file(modelPath),
    contextSize: 4096,
    format: const GemmaChatFormat(),
  );

  Future<String> ask(AgentHandle handle, String prompt) async {
    final response = await handle.chatClient.getResponse(
      messages: [ChatMessage.fromText(ChatRole.user, prompt)],
      options: ChatOptions(maxOutputTokens: 24, temperature: 0),
    );
    return response.text;
  }

  test(
    'multi-sequence: agents keep live contexts; eviction stashes and '
    'restores',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final cacheDir = await Directory.systemTemp.createTemp(
        'orchestrator_smoke_seq',
      );
      final events = <OrchestratorEvent>[];
      final orchestrator = LlamaOrchestrator(
        runtime: createLlamaRuntime(),
        cacheDirectory: cacheDir.path,
        sequenceSlots: 2,
      );
      orchestrator.events.listen(events.add);

      try {
        await orchestrator.loadModel(spec(), localPath: modelPath);
        expect(orchestrator.sequenceSlots, 2);
        expect(orchestrator.memoryEstimate, isNotNull);

        final a = orchestrator.registerAgent(const AgentProfile(id: 'a'));
        final b = orchestrator.registerAgent(const AgentProfile(id: 'b'));
        final c = orchestrator.registerAgent(const AgentProfile(id: 'c'));

        // a and b are resident side by side: switching emits no stash.
        expect(await ask(a, 'Say the word ALPHA.'), isNotEmpty);
        expect(await ask(b, 'Say the word BETA.'), isNotEmpty);
        expect(events.whereType<StateStashedEvent>(), isEmpty);

        // Returning to a is free — its sequence never went anywhere.
        expect(await ask(a, 'Now say GAMMA.'), isNotEmpty);
        expect(
          events.whereType<AgentActivatedEvent>().last.wasResident,
          isTrue,
        );

        // A third agent overflows the two slots: the LRU resident (b) is
        // stashed in RAM and its slot reused.
        expect(await ask(c, 'Say the word DELTA.'), isNotEmpty);
        final stashed = events.whereType<StateStashedEvent>().single;
        expect(stashed.agentId, 'b');
        expect(stashed.tokens, greaterThan(0));
        expect(stashed.bytes, greaterThan(0));

        // Bringing b back restores its stashed KV state.
        expect(await ask(b, 'Now say EPSILON.'), isNotEmpty);
        final restored = events.whereType<AgentActivatedEvent>().where(
          (e) => e.agentId == 'b' && e.restoredTokens > 0,
        );
        expect(
          restored,
          isNotEmpty,
          reason: 'the evicted agent should come back from the RAM stash',
        );
      } finally {
        await orchestrator.dispose();
        await cacheDir.delete(recursive: true);
      }
    },
  );

  test(
    'single-slot: switching swaps KV state through the RAM stash',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
    () async {
      final cacheDir = await Directory.systemTemp.createTemp(
        'orchestrator_smoke_stash',
      );
      final events = <OrchestratorEvent>[];
      final orchestrator = LlamaOrchestrator(
        runtime: createLlamaRuntime(),
        cacheDirectory: cacheDir.path,
      );
      orchestrator.events.listen(events.add);

      try {
        // Single-sequence mode keeps the drafter usable: when DRAFT_PATH
        // is provided, generations below run speculatively (MTP).
        await orchestrator.loadModel(
          spec(),
          localPath: modelPath,
          localMmprojPath: mmprojPath.isEmpty ? null : mmprojPath,
          localDraftPath: draftPath.isEmpty ? null : draftPath,
        );
        final db = orchestrator.registerAgent(
          const AgentProfile(id: 'database'),
        );
        final haiku = orchestrator.registerAgent(
          const AgentProfile(id: 'haiku'),
        );

        expect(await ask(db, 'Say the word TABLE.'), isNotEmpty);
        expect(await ask(haiku, 'Say the word MOON.'), isNotEmpty);

        // The swap went through the stash, not disk.
        final stashed = events.whereType<StateStashedEvent>().toList();
        expect(stashed, isNotEmpty);
        expect(stashed.first.agentId, 'database');
        expect(events.whereType<SnapshotSavedEvent>(), isEmpty);

        // Switching back restores database's stashed state.
        expect(await ask(db, 'Now say INDEX.'), isNotEmpty);
        final restored = events.whereType<AgentActivatedEvent>().where(
          (e) => e.agentId == 'database' && e.restoredTokens > 0,
        );
        expect(restored, isNotEmpty);
      } finally {
        await orchestrator.dispose();
        await cacheDir.delete(recursive: true);
      }
    },
  );
}
