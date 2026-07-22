/// Demo: two purpose-specific agents (a database expert and a haiku
/// writer) sharing one llama.cpp model through [LlamaOrchestrator].
///
/// Switching agents swaps KV-cache state instead of re-prefilling; the
/// event log at the bottom shows every swap, snapshot, and context
/// resize as it happens.
///
/// Run with a local GGUF:
///   flutter run -d macos --dart-define=MODEL_PATH=/path/to/model.gguf
/// or paste a model path / Hugging Face `resolve` URL into the field.
library;

import 'dart:async';
import 'dart:io';

import 'package:agents/agents.dart' show AgentSession;
import 'package:agents_llama/agents_llama.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';
import 'package:flutter/material.dart';
import 'package:llama_orchestrator/llama_orchestrator.dart';

const String _definedModelPath = String.fromEnvironment('MODEL_PATH');

/// Directory probed for a default model when no MODEL_PATH is defined;
/// defaults to this repo's `assets/` folder.
const String _definedAssetsDir = String.fromEnvironment('ASSETS_DIR');

/// Finds a default model GGUF: MODEL_PATH if given, otherwise the first
/// non-projector, non-drafter `.gguf` in the assets directory.
String _discoverDefaultModelPath() {
  if (_definedModelPath.isNotEmpty) return _definedModelPath;
  final home = Platform.environment['HOME'] ?? '.';
  final assetsDir = _definedAssetsDir.isNotEmpty
      ? _definedAssetsDir
      : '$home/Developer/agents_llama/assets';
  final dir = Directory(assetsDir);
  if (!dir.existsSync()) return '';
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

bool _isProjector(String fileName) =>
    fileName.toLowerCase().startsWith('mmproj');

bool _isDrafter(String fileName) {
  final lower = fileName.toLowerCase();
  return lower.startsWith('mtp') ||
      lower.contains('assistant') ||
      lower.contains('draft');
}

/// Finds a sibling artifact of [modelPath] matching [test], or null.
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

void main() {
  runApp(const OrchestratorExampleApp());
}

/// Root widget.
class OrchestratorExampleApp extends StatelessWidget {
  /// Creates the app.
  const OrchestratorExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'llama_orchestrator example',
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      ),
    ),
    home: const OrchestratorHomePage(),
  );
}

/// One demo agent: its orchestrator profile, persona, and transcript.
class DemoAgent {
  /// Creates the agent description.
  DemoAgent({
    required this.id,
    required this.label,
    required this.instructions,
  });

  /// Orchestrator agent id (also keys KV snapshots).
  final String id;

  /// UI label.
  final String label;

  /// System-prompt persona (carried on the agent's profile; the built
  /// `ChatClientAgent` applies it to every run).
  final String instructions;

  /// Display transcript (user and assistant turns). Conversation memory
  /// itself lives in [session] — the agent's own chat history.
  final List<ChatMessage> transcript = <ChatMessage>[];

  /// Handle from [LlamaOrchestrator.registerAgent]; set after load.
  AgentHandle? handle;

  /// The Agents Framework session holding this agent's history.
  AgentSession? session;
}

/// Main screen: model loader, agent switcher, chat, and event log.
class OrchestratorHomePage extends StatefulWidget {
  /// Creates the page.
  const OrchestratorHomePage({super.key});

  @override
  State<OrchestratorHomePage> createState() => _OrchestratorHomePageState();
}

class _OrchestratorHomePageState extends State<OrchestratorHomePage> {
  late final LlamaOrchestrator _orchestrator;
  late final List<DemoAgent> _agents;
  final TextEditingController _modelController = TextEditingController(
    text: _discoverDefaultModelPath(),
  );
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _transcriptScroll = ScrollController();
  final List<String> _eventLog = <String>[];
  StreamSubscription<OrchestratorEvent>? _events;

  int _selectedAgent = 0;
  bool _loading = false;
  bool _generating = false;
  double? _loadProgress;
  String? _error;
  String? _artifactSummary;
  MemorySnapshot? _memory;
  Timer? _memoryTimer;

  /// On: single sequence + the MTP drafter (speculative decoding, faster
  /// tokens, swaps go through the RAM stash). Off: one KV sequence per
  /// agent (free switching; llama.cpp drops the drafter in that mode).
  bool _speculative = false;

  DemoAgent get _agent => _agents[_selectedAgent];

  @override
  void initState() {
    super.initState();
    final loggerFactory = LoggerFactory.create((builder) {
      builder
        ..setMinimumLevel(LogLevel.debug)
        ..addDebug();
    });
    final home = Platform.environment['HOME'] ?? '.';
    _orchestrator = LlamaOrchestrator(
      runtime: createLlamaRuntime(loggerFactory: loggerFactory),
      cacheDirectory: '$home/Library/Caches/llama_orchestrator_example',
      loggerFactory: loggerFactory,
    );
    _events = _orchestrator.events.listen(_logEvent);
    _agents = [
      DemoAgent(
        id: 'database',
        label: 'Database agent',
        instructions:
            'You are a database engineer. Answer with concrete SQL '
            '(SQLite dialect) and short explanations. When asked to design '
            'schemas, emit CREATE TABLE statements.',
      ),
      DemoAgent(
        id: 'haiku',
        label: 'Haiku agent',
        instructions:
            'You are a poet. Respond to every request with a single haiku '
            '(5-7-5), nothing else.',
      ),
    ];
    final monitor = createSystemMemoryMonitor();
    _memoryTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final snapshot = await monitor.sample();
      if (mounted) setState(() => _memory = snapshot);
    });
  }

  @override
  void dispose() {
    _memoryTimer?.cancel();
    _events?.cancel();
    unawaited(_orchestrator.dispose());
    _modelController.dispose();
    _promptController.dispose();
    _transcriptScroll.dispose();
    super.dispose();
  }

  void _logEvent(OrchestratorEvent event) {
    final line = switch (event) {
      ModelLoadedEvent(:final contextTokens) =>
        'model loaded, n_ctx=$contextTokens',
      AgentActivatedEvent(
        :final agentId,
        :final restoredTokens,
        :final wasResident,
      ) =>
        wasResident
            ? 'activated "$agentId" (already resident in its own sequence)'
            : restoredTokens > 0
            ? 'activated "$agentId", restored $restoredTokens tokens'
            : 'activated "$agentId" (fresh context, will prefill)',
      StateStashedEvent(:final agentId, :final tokens, :final bytes) =>
        'stashed "$agentId" KV state in RAM ($tokens tokens, '
            '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB)',
      StashEvictedEvent(:final agentId) =>
        'dropped "$agentId" stash (over byte cap)',
      SnapshotSavedEvent(:final agentId, :final tokens) =>
        'saved "$agentId" KV state to disk ($tokens tokens)',
      SnapshotInvalidatedEvent(:final agentId) => 'dropped "$agentId" snapshot',
      AgentRegisteredEvent(:final agentId) => 'registered "$agentId"',
      AgentUnregisteredEvent(:final agentId) =>
        'unregistered "$agentId" and cleaned up its state',
      ContextResizedEvent(:final fromTokens, :final toTokens, :final reason) =>
        'context resized $fromTokens -> $toTokens (${reason.name})',
      MemoryCriticalEvent(:final requiredBytes) =>
        'MEMORY CRITICAL: need ${_formatBytes(requiredBytes)}',
    };
    final timestamp = DateTime.now().toIso8601String().substring(11, 19);
    setState(() => _eventLog.add('[$timestamp] $line'));
  }

  Future<void> _loadModel() async {
    final input = _modelController.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Enter a GGUF path or URL first.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _loadProgress = null;
    });
    try {
      final isUrl = input.startsWith('http');
      // Local models pull in sibling artifacts automatically: an
      // `mmproj*` GGUF enables vision, an `mtp*`/`*assistant*` GGUF is
      // the speculative drafter (used only in single-sequence mode).
      final mmprojPath = isUrl ? null : _siblingArtifact(input, _isProjector);
      final draftPath = isUrl || !_speculative
          ? null
          : _siblingArtifact(input, _isDrafter);
      final spec = ModelSpec(
        id: 'example-model',
        displayName: 'Example model',
        modelUrl: isUrl ? Uri.parse(input) : Uri.file(input),
        contextSize: 8192,
        format: const GemmaChatFormat(),
      );
      await _orchestrator.loadModel(
        spec,
        localPath: isUrl ? null : input,
        localMmprojPath: mmprojPath,
        localDraftPath: draftPath,
        sequenceSlots: _speculative ? 1 : _agents.length,
        onProgress: (progress) {
          if (mounted) setState(() => _loadProgress = progress);
        },
      );
      _artifactSummary = [
        if (mmprojPath != null) 'vision projector',
        if (draftPath != null) 'MTP drafter',
        _speculative
            ? 'single sequence (speculative)'
            : '${_agents.length} sequences',
      ].join(' · ');
      for (final agent in _agents) {
        agent.handle = _orchestrator.registerAgent(
          AgentProfile(
            id: agent.id,
            name: agent.label,
            instructions: agent.instructions,
          ),
        );
        agent.session = null;
      }
    } on Object catch (error) {
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final prompt = _promptController.text.trim();
    final handle = _agent.handle;
    if (prompt.isEmpty || handle == null || _generating) return;
    final agent = _agent;
    _promptController.clear();
    setState(() {
      _generating = true;
      _error = null;
      agent.transcript.add(ChatMessage.fromText(ChatRole.user, prompt));
      agent.transcript.add(ChatMessage.fromText(ChatRole.assistant, ''));
    });
    final reply = StringBuffer();
    try {
      // Drive the orchestrator-built AIAgent: the session carries this
      // agent's conversation history; the profile's instructions apply
      // automatically.
      agent.session ??= await handle.agent.createSession();
      final updates = handle.agent.runStreaming(
        agent.session,
        null,
        message: prompt,
      );
      await for (final update in updates) {
        reply.write(update.text);
        setState(() {
          agent.transcript[agent.transcript.length - 1] = ChatMessage.fromText(
            ChatRole.assistant,
            reply.toString(),
          );
        });
        _scrollToEnd();
      }
    } on Object catch (error) {
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _scrollToEnd() {
    if (!_transcriptScroll.hasClients) return;
    _transcriptScroll.jumpTo(_transcriptScroll.position.maxScrollExtent);
  }

  static String _formatBytes(int bytes) =>
      '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GiB';

  @override
  Widget build(BuildContext context) {
    final loaded = _orchestrator.isModelLoaded;
    return Scaffold(
      appBar: AppBar(
        title: const Text('llama_orchestrator — one model, many agents'),
      ),
      body: Column(
        children: [
          _ModelBar(
            controller: _modelController,
            loading: _loading,
            loaded: loaded,
            progress: _loadProgress,
            contextTokens: _orchestrator.contextTokens,
            memory: _memory,
            onLoad: _loadModel,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Switch(
                  value: _speculative,
                  onChanged: _loading
                      ? null
                      : (value) => setState(() => _speculative = value),
                ),
                const SizedBox(width: 4),
                const Expanded(
                  child: Text(
                    'MTP speculative decoding (single sequence; off = one '
                    'live KV sequence per agent). Applies on Load.',
                  ),
                ),
                if (_artifactSummary != null)
                  Text(
                    _artifactSummary!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SegmentedButton<int>(
              segments: [
                for (var i = 0; i < _agents.length; i++)
                  ButtonSegment(value: i, label: Text(_agents[i].label)),
              ],
              selected: {_selectedAgent},
              onSelectionChanged: _generating
                  ? null
                  : (selection) =>
                        setState(() => _selectedAgent = selection.first),
            ),
          ),
          Expanded(
            flex: 3,
            child: _TranscriptView(
              agent: _agent,
              controller: _transcriptScroll,
            ),
          ),
          _PromptBar(
            controller: _promptController,
            enabled: loaded && !_generating,
            onSend: _send,
          ),
          const Divider(height: 1),
          Expanded(child: _EventLog(lines: _eventLog)),
        ],
      ),
    );
  }
}

class _ModelBar extends StatelessWidget {
  const _ModelBar({
    required this.controller,
    required this.loading,
    required this.loaded,
    required this.progress,
    required this.contextTokens,
    required this.memory,
    required this.onLoad,
  });

  final TextEditingController controller;
  final bool loading;
  final bool loaded;
  final double? progress;
  final int contextTokens;
  final MemorySnapshot? memory;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) {
    final memoryText = memory == null
        ? ''
        : '  ·  free ${_gib(memory!.availableBytes)} / '
              '${_gib(memory!.totalBytes)}';
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
                labelText: 'GGUF path or Hugging Face resolve URL',
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: loading ? null : onLoad,
            child: loading
                ? Text(
                    progress == null
                        ? 'Loading…'
                        : '${(progress! * 100).toStringAsFixed(0)}%',
                  )
                : Text(loaded ? 'Reload' : 'Load'),
          ),
          const SizedBox(width: 8),
          Text(
            loaded ? 'n_ctx $contextTokens$memoryText' : 'no model$memoryText',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  static String _gib(int bytes) =>
      '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}G';
}

class _TranscriptView extends StatelessWidget {
  const _TranscriptView({required this.agent, required this.controller});

  final DemoAgent agent;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: agent.transcript.length,
      itemBuilder: (context, index) {
        final message = agent.transcript[index];
        final isUser = message.role == ChatRole.user;
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(maxWidth: 560),
            decoration: BoxDecoration(
              color: isUser
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(message.text.isEmpty ? '…' : message.text),
          ),
        );
      },
    );
  }
}

class _PromptBar extends StatelessWidget {
  const _PromptBar({
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            enabled: enabled,
            onSubmitted: (_) => onSend(),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
              hintText: 'Ask this agent something…',
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          onPressed: enabled ? onSend : null,
          icon: const Icon(Icons.send),
        ),
      ],
    ),
  );
}

class _EventLog extends StatelessWidget {
  const _EventLog({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      itemCount: lines.length,
      itemBuilder: (context, index) =>
          Text(lines[lines.length - 1 - index], style: style),
    );
  }
}
