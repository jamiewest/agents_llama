/// Agents DevUI example: three agents routed across a local Gemma model
/// and (optionally) an OpenAI-compatible API backend.
///
/// Run with a local GGUF (Gemma-family):
///   flutter run -d macos --dart-define=MODEL_PATH=/path/to/model.gguf
///
/// Point an OpenAI-compatible backend (LM Studio, llama-server, OpenAI):
///   --dart-define=OPENAI_BASE_URL=http://localhost:1234/v1 \
///   --dart-define=OPENAI_MODEL=gemma-4 \
///   --dart-define=OPENAI_API_KEY=lm-studio
///
/// With no MODEL_PATH the first `.gguf` in this repo's `assets/` directory
/// is used (override the directory with `--dart-define=ASSETS_DIR=…`); a
/// sibling `mmproj*.gguf` is picked up automatically to enable vision.
/// With neither model nor API configured the UI still launches and the
/// router reports every candidate rejection in the Insights log.
library;

import 'dart:async';
import 'dart:io';

import 'package:agents_devui/agents_devui.dart';
import 'package:agents_llama/agents_llama.dart';
import 'package:agents_router/agents_router.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';
import 'package:flutter/material.dart';
import 'package:llama_orchestrator/llama_orchestrator.dart';

const _definedModelPath = String.fromEnvironment('MODEL_PATH');
const _definedAssetsDir = String.fromEnvironment('ASSETS_DIR');
const _openAiBaseUrl = String.fromEnvironment('OPENAI_BASE_URL');
const _openAiModel = String.fromEnvironment('OPENAI_MODEL');
const _openAiApiKey = String.fromEnvironment(
  'OPENAI_API_KEY',
  defaultValue: 'unused',
);

/// Locates this repo's `assets/` directory: ASSETS_DIR if defined,
/// otherwise the first `assets/` folder found walking up from the running
/// executable (works from `flutter run` and a built .app inside the
/// repo), falling back to `~/Developer/agents_llama/assets`.
Directory? _discoverAssetsDir() {
  if (_definedAssetsDir.isNotEmpty) {
    final dir = Directory(_definedAssetsDir);
    return dir.existsSync() ? dir : null;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  while (dir.path != dir.parent.path) {
    final candidate = Directory('${dir.path}/assets');
    if (candidate.existsSync() &&
        candidate.listSync().any(
              (e) => e is File && e.path.endsWith('.gguf'),
            )) {
      return candidate;
    }
    dir = dir.parent;
  }
  final home = Platform.environment['HOME'] ?? '.';
  final fallback = Directory('$home/Developer/agents_llama/assets');
  return fallback.existsSync() ? fallback : null;
}

bool _isProjector(String name) => name.toLowerCase().startsWith('mmproj');

bool _isDrafter(String name) {
  final lower = name.toLowerCase();
  return lower.startsWith('mtp') ||
      lower.contains('assistant') ||
      lower.contains('draft');
}

String _discoverModelPath() {
  if (_definedModelPath.isNotEmpty) return _definedModelPath;
  final dir = _discoverAssetsDir();
  if (dir == null) return '';
  for (final entry in dir.listSync()) {
    final name = entry.uri.pathSegments.last;
    if (entry is File &&
        name.endsWith('.gguf') &&
        !_isProjector(name) &&
        !_isDrafter(name)) {
      return entry.path;
    }
  }
  return '';
}

/// Finds a sibling `.gguf` of [modelPath] matching [test], or null.
String? _siblingArtifact(String modelPath, bool Function(String name) test) {
  final dir = File(modelPath).parent;
  if (!dir.existsSync()) return null;
  for (final entry in dir.listSync()) {
    final name = entry.uri.pathSegments.last;
    if (entry is File && name.endsWith('.gguf') && test(name)) {
      return entry.path;
    }
  }
  return null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final loggerFactory = LoggerFactory.create((builder) {
    builder
      ..setMinimumLevel(LogLevel.debug)
      ..addDebug();
  });

  final home = Platform.environment['HOME'] ?? '.';
  final orchestrator = LlamaOrchestrator(
    runtime: createLlamaRuntime(loggerFactory: loggerFactory),
    cacheDirectory: '$home/Library/Caches/agents_devui_example',
    loggerFactory: loggerFactory,
  );

  final router = AgentsRouter(loggerFactory: loggerFactory)
    ..registerBackend(
      LlamaBackend(orchestrator, loggerFactory: loggerFactory),
    );

  if (_openAiBaseUrl.isNotEmpty && _openAiModel.isNotEmpty) {
    router.registerBackend(ApiBackend(
      descriptor: const BackendDescriptor(
        id: 'openai-compatible',
        kind: BackendKind.api,
        displayName: 'OpenAI-compatible API',
        capabilities: CapabilitySet({
          AgentCapability.textGeneration,
          AgentCapability.streaming,
          AgentCapability.toolCalling,
          AgentCapability.vision,
          AgentCapability.structuredOutput,
        }),
        cost: TokenCost(inputPerMillion: 0.5, outputPerMillion: 1.5),
        locality: DataLocality.cloud,
      ),
      clientFactory: (spec) => OpenAIChatClient(
        _openAiModel,
        _openAiApiKey,
        options: OpenAIClientOptions(endpoint: Uri.parse(_openAiBaseUrl)),
      ),
      loggerFactory: loggerFactory,
    ));
  }

  router
    ..registerAgent(const RoutedAgentSpec(
      id: 'database',
      name: 'Database agent',
      description: 'Answers with concrete SQLite SQL and short '
          'explanations.',
      instructions: 'You are a database engineer. Answer with concrete SQL '
          '(SQLite dialect) and short explanations. When asked to design '
          'schemas, emit CREATE TABLE statements.',
    ))
    ..registerAgent(const RoutedAgentSpec(
      id: 'haiku',
      name: 'Haiku agent',
      description: 'Replies to everything with a single 5-7-5 haiku.',
      instructions: 'You are a poet. Respond to every request with a single '
          'haiku (5-7-5), nothing else.',
      maxLocality: DataLocality.onDevice,
    ))
    ..registerAgent(const RoutedAgentSpec(
      id: 'researcher',
      name: 'Research agent',
      description: 'Prefers the API backend under a small budget, falls '
          'back to local.',
      instructions: 'You are a meticulous research assistant. Answer '
          'concisely and cite your reasoning.',
      preferredBackendIds: ['openai-compatible'],
      budgetUsd: 1.0,
    ));

  unawaited(
    _loadLocalModel(orchestrator, loggerFactory.createLogger('example')),
  );
  runDevUi(router: router, loggerFactory: loggerFactory);
}

/// Loads the local model in the background; until it finishes the llama
/// backend reports unavailable and routing falls through to the API
/// backend (if configured) — watch it happen in the Insights log.
Future<void> _loadLocalModel(
  LlamaOrchestrator orchestrator,
  Logger logger,
) async {
  final modelPath = _discoverModelPath();
  if (modelPath.isEmpty) {
    logger.logInformation(
      'No MODEL_PATH and nothing in assets/ — running without a local '
      'model.',
    );
    return;
  }
  final mmprojPath = _siblingArtifact(modelPath, _isProjector);
  try {
    await orchestrator.loadModel(
      ModelSpec(
        id: 'local-gemma',
        displayName: 'Local Gemma',
        modelUrl: Uri.file(modelPath),
        mmprojUrl: mmprojPath == null ? null : Uri.file(mmprojPath),
        contextSize: 8192,
        format: const GemmaChatFormat(),
      ),
      localPath: modelPath,
      localMmprojPath: mmprojPath,
      sequenceSlots: 3,
    );
    logger.logInformation(
      'Loaded $modelPath'
      '${mmprojPath == null ? '' : ' (+vision projector)'}.',
    );
  } on Object catch (error) {
    logger.logError('Model load failed.', error: error);
  }
}
