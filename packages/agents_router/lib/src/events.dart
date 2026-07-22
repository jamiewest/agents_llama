/// Events the router emits for observers (dev UI, logging).
library;

import 'package:extensions/ai.dart';

import 'backend.dart';
import 'policy.dart';

sealed class RouterEvent {
  const RouterEvent();
}

final class BackendRegisteredEvent extends RouterEvent {
  const BackendRegisteredEvent(this.descriptor);
  final BackendDescriptor descriptor;
}

final class AgentRegisteredEvent extends RouterEvent {
  const AgentRegisteredEvent(this.agentId);
  final String agentId;
}

final class AgentUnregisteredEvent extends RouterEvent {
  const AgentUnregisteredEvent(this.agentId);
  final String agentId;
}

final class RouteResolvedEvent extends RouterEvent {
  const RouteResolvedEvent(this.agentId, this.decision);
  final String agentId;
  final RoutingDecision decision;
}

/// A previously working backend failed and the router re-placed the agent.
final class RouteFallbackEvent extends RouterEvent {
  const RouteFallbackEvent(this.agentId, this.failedBackendId, this.error);
  final String agentId;
  final String failedBackendId;
  final Object error;
}

final class UsageRecordedEvent extends RouterEvent {
  const UsageRecordedEvent({
    required this.agentId,
    required this.backendId,
    required this.usage,
    required this.costUsd,
  });

  final String agentId;
  final String backendId;
  final UsageDetails usage;
  final double costUsd;
}

/// Spend for [agentId] crossed its spec's budget; paid backends are now
/// ineligible for it.
final class BudgetExhaustedEvent extends RouterEvent {
  const BudgetExhaustedEvent(this.agentId, this.spentUsd, this.budgetUsd);
  final String agentId;
  final double spentUsd;
  final double budgetUsd;
}

/// No backend could serve the agent; [rejections] says why each candidate
/// was ruled out.
final class RouteFailedEvent extends RouterEvent {
  const RouteFailedEvent(this.agentId, this.rejections);
  final String agentId;
  final List<CandidateRejection> rejections;
}
