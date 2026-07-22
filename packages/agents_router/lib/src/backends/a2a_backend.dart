/// Remote agent backend speaking the A2A protocol.
library;

import 'package:a2a/a2a.dart' hide Logger, A2AAgent;
import 'package:agents/agents.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';

import '../agent_spec.dart';
import '../backend.dart';

/// Places agents on a remote A2A peer via the `agents` package's [A2AAgent].
///
/// The remote peer owns its own instructions and tools, so a
/// [RoutedAgentSpec]'s `instructions`/`tools` do not apply here — only
/// identity fields are forwarded. A2A responses carry no usage details, so
/// runs through this backend are unmetered (the wrap seam has no
/// [ChatClient] to decorate).
final class A2ABackend extends AgentBackend {
  A2ABackend({
    required this.descriptor,
    required this.client,
    this._loggerFactory,
  });

  @override
  final BackendDescriptor descriptor;

  final A2AClient client;

  final LoggerFactory? _loggerFactory;

  @override
  Future<bool> isAvailable() async {
    try {
      await client.getAgentCard();
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  }) async =>
      A2AAgent(
        client,
        id: spec.id,
        name: spec.name ?? spec.id,
        description: spec.description,
        loggerFactory: _loggerFactory,
      );
}
