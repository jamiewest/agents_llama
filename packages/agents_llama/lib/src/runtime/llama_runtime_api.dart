import 'dart:typed_data';

import '../models/model_spec.dart';

/// Browser asset URL for the wllama WebAssembly runtime.
const String llamaWasmAssetPath =
    'assets/packages/agents_llama/lib/assets/wasm/wllama.wasm';

/// Reports model load/download progress as a value from 0 to 1.
typedef LlamaLoadProgress = void Function(double progress);

/// One conversation turn in a structured, engine-neutral shape.
///
/// [LlamaSession.generate] receives the fully rendered prompt string, which
/// is all a token-in/token-out engine needs. Engines whose multimodal path is
/// message-level (the web runtime drives wllama's chat-completion API for
/// image turns) additionally need the conversation as discrete turns; this
/// type carries that view alongside the rendered prompt.
class LlamaChatTurn {
  /// Creates a turn with [role], its concatenated [text], and any [images] or
  /// [audio].
  const LlamaChatTurn({
    required this.role,
    required this.text,
    this.images = const <Uint8List>[],
    this.audio = const <Uint8List>[],
  });

  /// The chat role: `'system'`, `'user'`, or `'assistant'`.
  final String role;

  /// The turn's text content.
  final String text;

  /// Raw encoded image bytes attached to this turn.
  ///
  /// Kept separate from [audio] because the message-level multimodal path
  /// (wllama's chat-completion API) labels each content part by kind
  /// (`{type: 'image'}` vs `{type: 'audio'}`).
  final List<Uint8List> images;

  /// Raw encoded audio bytes attached to this turn (e.g. WAV), for models with
  /// an audio-capable projector (Gemma 4). See [images] for why kinds are split.
  final List<Uint8List> audio;
}

/// Token accounting for one completed generation run, engine-neutral.
class LlamaGenerationStats {
  /// Creates a [LlamaGenerationStats].
  const LlamaGenerationStats({
    required this.promptTokenCount,
    required this.cachedTokenCount,
    required this.generatedTokenCount,
  });

  /// Prompt tokens fed to the model (including any reused cache prefix).
  final int promptTokenCount;

  /// Prompt tokens served from a reused KV-cache prefix.
  final int cachedTokenCount;

  /// Tokens generated.
  final int generatedTokenCount;
}

/// Invoked once per generation with the run's token accounting.
typedef LlamaStatsCallback = void Function(LlamaGenerationStats stats);

/// A loaded llama-family model session.
///
/// Implementations must yield text with stop sequences removed and terminate at
/// the first stop sequence.
abstract interface class LlamaSession {
  /// Generates text for [prompt], yielding decoded pieces as they arrive.
  ///
  /// [media] carries encoded media bytes (image or audio) referenced by the
  /// markers embedded in [prompt], in marker order; mtmd auto-detects each
  /// blob's kind. Used by runtimes that consume the rendered [prompt] directly.
  ///
  /// [turns] is an optional structured view of the same conversation, used by
  /// runtimes whose multimodal path is message-level; runtimes that consume
  /// the rendered [prompt] directly ignore it.
  ///
  /// [onStats] is invoked once with the run's token accounting when the
  /// engine reports it; engines that cannot count tokens may never call it.
  Stream<String> generate(
    String prompt, {
    int maxTokens = 256,
    double temperature = 0.8,
    int? topK,
    double? topP,
    int? seed,
    List<String> stopSequences = const <String>[],
    List<Uint8List>? media,
    List<LlamaChatTurn>? turns,
    LlamaStatsCallback? onStats,
  });

  /// Requests cancellation of any in-flight generation.
  Future<void> cancel();

  /// Releases resources held by this session.
  Future<void> dispose();
}

/// Cross-platform loader for local llama-family model sessions.
abstract interface class LlamaRuntime {
  /// Whether the engine can run inference on multiple threads.
  ///
  /// Native runtimes always can. The web runtime can only when the page is
  /// cross-origin isolated (served with `Cross-Origin-Opener-Policy` and
  /// `Cross-Origin-Embedder-Policy` headers), because wasm threads need
  /// `SharedArrayBuffer`. Without isolation, wllama silently falls back to a
  /// single thread and generation becomes slow enough to look like a hang for
  /// multi-billion-parameter models — surface this to the user.
  bool get supportsMultiThreading;

  /// Loads [spec], optionally using already-resolved local artifacts.
  ///
  /// [localPath], [localMmprojPath], and [localDraftPath] are filesystem
  /// paths on native platforms and blob object URLs on the web. When absent,
  /// runtimes fall back to the spec's artifact URLs where supported.
  Future<LlamaSession> loadModel(
    ModelSpec spec, {
    String? localPath,
    String? localMmprojPath,
    String? localDraftPath,
    LlamaLoadProgress? onProgress,
  });
}
