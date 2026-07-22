/// The decision procedure: which backend serves an agent, and why.
library;

import 'agent_spec.dart';
import 'backend.dart';
import 'cost.dart';

/// Why a candidate backend was ruled out.
enum RejectionReason {
  missingCapability,
  contextTooSmall,
  localityViolation,
  budgetExhausted,
  unavailable,
  excluded,
}

final class CandidateRejection {
  const CandidateRejection(this.backendId, this.reason, [this.detail]);
  final String backendId;
  final RejectionReason reason;
  final String? detail;

  @override
  String toString() =>
      '$backendId: ${reason.name}${detail == null ? '' : ' ($detail)'}';
}

final class RoutingDecision {
  const RoutingDecision({
    required this.backend,
    required this.rationale,
    this.rejections = const [],
  });

  final AgentBackend backend;

  /// Human-readable one-liner for logs and the dev UI.
  final String rationale;

  /// Candidates ruled out on the way to this decision.
  final List<CandidateRejection> rejections;
}

/// Thrown by [RoutingPolicy.decide] when no backend qualifies.
final class NoBackendAvailable implements Exception {
  const NoBackendAvailable(this.agentId, this.rejections);
  final String agentId;
  final List<CandidateRejection> rejections;

  @override
  String toString() =>
      'NoBackendAvailable($agentId): ${rejections.join('; ')}';
}

/// Default routing policy.
///
/// Filters candidates in order — exclusion list, capability set, context
/// window, locality, budget — then ranks the survivors:
///
/// 1. spec preference ([RoutedAgentSpec.preferredBackendIds] order),
/// 2. cheaper [TokenCost] first (local free backends win ties upward),
/// 3. registration order.
///
/// Availability is probed last, best-ranked first, so one slow/unavailable
/// backend only costs a probe, not a reorder.
class RoutingPolicy {
  const RoutingPolicy();

  Future<RoutingDecision> decide(
    RoutedAgentSpec spec,
    List<AgentBackend> backends, {
    required UsageLedger ledger,
    Set<String> exclude = const {},
  }) async {
    final rejections = <CandidateRejection>[];
    final candidates = <AgentBackend>[];

    final overBudget = spec.budgetUsd != null &&
        ledger.spentUsd(agentId: spec.id) >= spec.budgetUsd!;

    for (final backend in backends) {
      final d = backend.descriptor;
      if (exclude.contains(d.id)) {
        rejections.add(CandidateRejection(d.id, RejectionReason.excluded));
        continue;
      }
      if (!d.capabilities.capabilities
          .containsAll(spec.requirements.required)) {
        rejections.add(CandidateRejection(
          d.id,
          RejectionReason.missingCapability,
          d.capabilities.missingFor(spec.requirements).map((c) => c.name).join(
                ', ',
              ),
        ));
        continue;
      }
      if (!d.capabilities.satisfies(spec.requirements)) {
        rejections.add(CandidateRejection(
          d.id,
          RejectionReason.contextTooSmall,
          'needs ${spec.requirements.minContextTokens}, '
          'has ${d.capabilities.maxContextTokens}',
        ));
        continue;
      }
      if (!spec.maxLocality.permits(d.locality)) {
        rejections.add(CandidateRejection(
          d.id,
          RejectionReason.localityViolation,
          'agent allows ${spec.maxLocality.name}, backend is '
          '${d.locality.name}',
        ));
        continue;
      }
      if (overBudget && !d.cost.isFree) {
        rejections.add(CandidateRejection(
          d.id,
          RejectionReason.budgetExhausted,
          'spent ${ledger.spentUsd(agentId: spec.id).toStringAsFixed(4)} of '
          '${spec.budgetUsd}',
        ));
        continue;
      }
      candidates.add(backend);
    }

    candidates.sort((a, b) {
      final prefA = _preferenceRank(spec, a.descriptor.id);
      final prefB = _preferenceRank(spec, b.descriptor.id);
      if (prefA != prefB) return prefA.compareTo(prefB);
      final costA = _rankCost(a.descriptor.cost);
      final costB = _rankCost(b.descriptor.cost);
      if (costA != costB) return costA.compareTo(costB);
      return backends.indexOf(a).compareTo(backends.indexOf(b));
    });

    for (final backend in candidates) {
      if (await backend.isAvailable()) {
        return RoutingDecision(
          backend: backend,
          rationale: _rationale(spec, backend, overBudget: overBudget),
          rejections: rejections,
        );
      }
      rejections.add(
        CandidateRejection(backend.descriptor.id, RejectionReason.unavailable),
      );
    }

    throw NoBackendAvailable(spec.id, rejections);
  }

  int _preferenceRank(RoutedAgentSpec spec, String backendId) {
    final preferred = spec.preferredBackendIds;
    if (preferred == null) return 0;
    final index = preferred.indexOf(backendId);
    return index >= 0 ? index : preferred.length;
  }

  double _rankCost(TokenCost cost) =>
      cost.inputPerMillion + cost.outputPerMillion;

  String _rationale(
    RoutedAgentSpec spec,
    AgentBackend backend, {
    required bool overBudget,
  }) {
    final d = backend.descriptor;
    final parts = <String>[
      if (spec.preferredBackendIds?.contains(d.id) ?? false) 'preferred',
      d.cost.isFree ? 'free' : 'paid',
      d.locality.name,
      if (overBudget) 'budget exhausted — free backends only',
    ];
    return '${d.id}: ${parts.join(', ')}';
  }
}
