/// Remote API backend over any [ChatClient] (OpenAI-compatible, Gemini, …).
library;

import 'package:agents/agents.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';

import '../agent_spec.dart';
import '../backend.dart';

/// Places agents on a hosted chat API.
///
/// [clientFactory] builds the transport client per agent (e.g.
/// `OpenAIChatClient(model, key, options: …)` from `package:extensions` or
/// `GeminiChatClient` from `package:agents`); the router's metering wrapper
/// is applied around it.
final class ApiBackend extends AgentBackend {
  ApiBackend({
    required this.descriptor,
    required this.clientFactory,
    this.availabilityProbe,
    this._loggerFactory,
  });

  @override
  final BackendDescriptor descriptor;

  final ChatClient Function(RoutedAgentSpec spec) clientFactory;

  final LoggerFactory? _loggerFactory;

  /// Optional health probe; without one the API is assumed reachable.
  final Future<bool> Function()? availabilityProbe;

  @override
  Future<bool> isAvailable() =>
      availabilityProbe?.call() ?? Future.value(true);

  @override
  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  }) async =>
      ChatClientAgent(
        wrapClient(clientFactory(spec)),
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
