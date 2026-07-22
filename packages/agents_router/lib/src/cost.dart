/// Token pricing and cumulative usage accounting.
library;

import 'package:extensions/ai.dart';

/// Per-token pricing for a backend, in USD per million tokens.
final class TokenCost {
  const TokenCost({
    required this.inputPerMillion,
    required this.outputPerMillion,
  });

  /// Local inference: no marginal token cost.
  static const TokenCost free =
      TokenCost(inputPerMillion: 0, outputPerMillion: 0);

  final double inputPerMillion;
  final double outputPerMillion;

  bool get isFree => inputPerMillion == 0 && outputPerMillion == 0;

  /// Dollar cost of [usage] under this pricing. Missing counts price as zero.
  double estimateUsd(UsageDetails usage) {
    final input = usage.inputTokenCount ?? 0;
    final output = usage.outputTokenCount ?? 0;
    return input * inputPerMillion / 1e6 + output * outputPerMillion / 1e6;
  }
}

/// Aggregated tokens + dollars for one (agent, backend) pair or a rollup.
final class UsageTotals {
  UsageTotals()
      : usage = UsageDetails(inputTokenCount: 0, outputTokenCount: 0),
        costUsd = 0,
        responses = 0;

  final UsageDetails usage;
  double costUsd;
  int responses;

  void addSample(UsageDetails sample, double sampleCostUsd) {
    usage.add(sample);
    costUsd += sampleCostUsd;
    responses += 1;
  }

  void addTotals(UsageTotals other) {
    usage.add(other.usage);
    costUsd += other.costUsd;
    responses += other.responses;
  }
}

/// Records every response's [UsageDetails] keyed by agent and backend.
///
/// The ledger is the single source of truth the routing policy consults for
/// budget decisions and the dev UI reads for usage charts.
final class UsageLedger {
  final Map<String, Map<String, UsageTotals>> _byAgent = {};

  /// Records one response's usage. Returns the dollar cost of the sample.
  double record({
    required String agentId,
    required String backendId,
    required UsageDetails usage,
    required TokenCost cost,
  }) {
    final sampleCost = cost.estimateUsd(usage);
    final perBackend = _byAgent.putIfAbsent(agentId, () => {});
    perBackend
        .putIfAbsent(backendId, UsageTotals.new)
        .addSample(usage, sampleCost);
    return sampleCost;
  }

  /// Totals filtered by agent and/or backend; both null = everything.
  UsageTotals totals({String? agentId, String? backendId}) {
    final rollup = UsageTotals();
    for (final MapEntry(key: agent, value: perBackend) in _byAgent.entries) {
      if (agentId != null && agent != agentId) continue;
      for (final MapEntry(key: backend, value: totals) in perBackend.entries) {
        if (backendId != null && backend != backendId) continue;
        rollup.addTotals(totals);
      }
    }
    return rollup;
  }

  double spentUsd({String? agentId, String? backendId}) =>
      totals(agentId: agentId, backendId: backendId).costUsd;

  /// Snapshot of per-backend totals for [agentId] (dev UI drill-down).
  Map<String, UsageTotals> byBackend(String agentId) =>
      Map.unmodifiable(_byAgent[agentId] ?? const {});
}
