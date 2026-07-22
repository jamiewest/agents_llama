/// Local llama.cpp backend, backed by a [LlamaOrchestrator].
library;

import 'package:agents/agents.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';
import 'package:llama_orchestrator/llama_orchestrator.dart';

import '../agent_spec.dart';
import '../backend.dart';
import '../capability.dart';
import '../cost.dart';
import '../locality.dart';

/// Places agents on a locally loaded model via [LlamaOrchestrator].
///
/// The orchestrator keeps handling KV residency (multi-sequence / stash /
/// snapshots) underneath; this adapter maps a [RoutedAgentSpec] to an
/// [AgentProfile] and rebuilds the agent around the handle's activating
/// [AgentHandle.chatClient] so the router's metering wrapper sits in the
/// stack.
final class LlamaBackend extends AgentBackend {
  LlamaBackend(
    this.orchestrator, {
    String id = 'llama-local',
    String? displayName,
    CapabilitySet? capabilities,
    this._loggerFactory,
  }) : descriptor = BackendDescriptor(
          id: id,
          kind: BackendKind.local,
          displayName: displayName ?? 'Local llama.cpp',
          capabilities: capabilities ?? defaultCapabilities,
          cost: TokenCost.free,
          locality: DataLocality.onDevice,
        );

  /// Gemma-class local models: text, streaming, tools, vision (with an
  /// mmproj), thinking. Structured output is not enforced engine-side.
  static const defaultCapabilities = CapabilitySet({
    AgentCapability.textGeneration,
    AgentCapability.streaming,
    AgentCapability.toolCalling,
    AgentCapability.vision,
    AgentCapability.thinking,
  });

  final LlamaOrchestrator orchestrator;

  final LoggerFactory? _loggerFactory;

  @override
  final BackendDescriptor descriptor;

  @override
  Future<bool> isAvailable() async => orchestrator.isModelLoaded;

  @override
  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  }) async {
    final handle = orchestrator.agent(spec.id) ??
        orchestrator.registerAgent(AgentProfile(
          id: spec.id,
          name: spec.name,
          description: spec.description,
        ));
    // Instructions/tools are supplied here, on the agent we build, rather
    // than on the profile — the profile-built agent is bypassed so the
    // metering wrapper can sit directly on the activating chat client.
    return ChatClientAgent(
      wrapClient(handle.chatClient),
      loggerFactory: _loggerFactory,
      options: ChatClientAgentOptions()
        ..id = spec.id
        ..name = spec.name ?? spec.id
        ..description = spec.description
        ..chatOptions = spec.instructions == null && spec.tools == null
            ? null
            : ChatOptions(
                instructions: spec.instructions,
                tools: spec.tools,
              ),
    );
  }

  @override
  Future<void> releaseAgent(RoutedAgentSpec spec) async {
    await orchestrator.unregisterAgent(spec.id);
  }
}
