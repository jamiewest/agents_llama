/// Backend-independent description of an agent the router can place.
library;

import 'package:extensions/ai.dart';

import 'capability.dart';
import 'locality.dart';

final class RoutedAgentSpec {
  const RoutedAgentSpec({
    required this.id,
    this.name,
    this.description,
    this.instructions,
    this.tools,
    this.requirements = CapabilityRequirements.none,
    this.maxLocality = DataLocality.cloud,
    this.budgetUsd,
    this.preferredBackendIds,
  });

  /// Stable identifier, unique within a router.
  final String id;

  /// Display name; defaults to [id] where a name is needed.
  final String? name;

  final String? description;

  /// System instructions applied on backends that accept them (local llama
  /// and API backends). A2A backends own their instructions remotely.
  final String? instructions;

  /// Tools, likewise applied only on backends that execute tools locally.
  final List<AITool>? tools;

  /// What any serving backend must be able to do.
  final CapabilityRequirements requirements;

  /// How far this agent's conversation data may travel.
  /// [DataLocality.onDevice] pins the agent to local inference.
  final DataLocality maxLocality;

  /// Cumulative spend cap in USD. Once the ledger shows this much spent for
  /// the agent, paid backends are no longer eligible; free ones still are.
  final double? budgetUsd;

  /// Ordered backend preference; listed backends outrank unlisted ones,
  /// earlier entries outrank later. Within equal preference the policy
  /// ranks by cost.
  final List<String>? preferredBackendIds;
}
