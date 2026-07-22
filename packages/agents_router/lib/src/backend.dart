/// The backend abstraction the router places agents onto.
library;

import 'package:agents/agents.dart';
import 'package:extensions/ai.dart';

import 'agent_spec.dart';
import 'capability.dart';
import 'cost.dart';
import 'locality.dart';

enum BackendKind { local, api, a2a }

/// Static facts about a backend the routing policy decides on.
final class BackendDescriptor {
  const BackendDescriptor({
    required this.id,
    required this.kind,
    required this.capabilities,
    this.displayName,
    this.cost = TokenCost.free,
    this.locality = DataLocality.cloud,
  });

  final String id;
  final BackendKind kind;
  final CapabilitySet capabilities;
  final String? displayName;
  final TokenCost cost;
  final DataLocality locality;
}

/// A place agents can run.
///
/// [buildAgent] receives a [wrapClient] decorator that implementations MUST
/// apply to the [ChatClient] they build the agent around, so the router can
/// meter usage uniformly. Backends with no client seam (A2A) skip it and go
/// unmetered.
abstract class AgentBackend {
  BackendDescriptor get descriptor;

  /// Cheap health probe consulted at resolve time. Implementations should
  /// answer from local state (model loaded? card fetched?) rather than a
  /// slow network round-trip where possible.
  Future<bool> isAvailable();

  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  });

  /// Releases any per-agent state held for [spec] (registry entries, KV
  /// snapshots). Called when the router unregisters the agent.
  Future<void> releaseAgent(RoutedAgentSpec spec) async {}
}
