/// The router: registry of backends and agent specs, and the resolve step
/// that binds one to the other.
library;

import 'dart:async';

import 'package:agents/agents.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';

import 'agent_spec.dart';
import 'backend.dart';
import 'cost.dart';
import 'events.dart';
import 'metering_chat_client.dart';
import 'policy.dart';

/// An agent bound to the backend the policy chose for it.
final class RoutedAgent {
  const RoutedAgent({
    required this.spec,
    required this.decision,
    required this.agent,
  });

  final RoutedAgentSpec spec;
  final RoutingDecision decision;

  /// The live agent on the chosen backend. Sessions created from it are
  /// backend-specific; a later resolve to the same backend returns the same
  /// instance so sessions stay valid.
  final AIAgent agent;

  String get backendId => decision.backend.descriptor.id;
}

/// Routes [RoutedAgentSpec]s onto [AgentBackend]s.
///
/// Register backends and agent specs in any order, then [resolve] an agent
/// id to a [RoutedAgent]. Resolution applies the [RoutingPolicy] (capability
/// → locality → budget filters, preference/cost ranking, availability
/// probing) and reports each decision plus all metered usage on [events].
///
/// Fallback model: unavailability is handled *at resolve time* — the policy
/// walks ranked candidates until a live one answers. If a backend fails
/// mid-run, re-resolve with its id in `exclude` to get the next candidate
/// (conversation state does not transfer across backends).
final class AgentsRouter {
  AgentsRouter({
    RoutingPolicy? policy,
    UsageLedger? ledger,
    LoggerFactory? loggerFactory,
  })  : policy = policy ?? const RoutingPolicy(),
        ledger = ledger ?? UsageLedger(),
        _logger = (loggerFactory ?? NullLoggerFactory.instance)
            .createLogger('AgentsRouter');

  final RoutingPolicy policy;
  final UsageLedger ledger;
  final Logger _logger;

  final List<AgentBackend> _backends = [];
  final Map<String, RoutedAgentSpec> _specs = {};
  final Map<String, AIAgent> _builtAgents = {};
  final Set<String> _budgetFlagged = {};
  final _events = StreamController<RouterEvent>.broadcast();

  Stream<RouterEvent> get events => _events.stream;

  List<AgentBackend> get backends => List.unmodifiable(_backends);
  List<RoutedAgentSpec> get agentSpecs =>
      List.unmodifiable(_specs.values.toList());
  RoutedAgentSpec? spec(String agentId) => _specs[agentId];

  void registerBackend(AgentBackend backend) {
    final id = backend.descriptor.id;
    if (_backends.any((b) => b.descriptor.id == id)) {
      throw ArgumentError('backend "$id" already registered');
    }
    _backends.add(backend);
    _logger.logInformation(
      'Backend "$id" registered (${backend.descriptor.kind.name}, '
      '${backend.descriptor.locality.name}).',
    );
    _events.add(BackendRegisteredEvent(backend.descriptor));
  }

  void registerAgent(RoutedAgentSpec spec) {
    if (_specs.containsKey(spec.id)) {
      throw ArgumentError('agent "${spec.id}" already registered');
    }
    _specs[spec.id] = spec;
    _logger.logDebug('Agent "${spec.id}" registered.');
    _events.add(AgentRegisteredEvent(spec.id));
  }

  Future<void> unregisterAgent(String agentId) async {
    final spec = _specs.remove(agentId);
    if (spec == null) return;
    for (final backend in _backends) {
      final key = _agentKey(agentId, backend.descriptor.id);
      if (_builtAgents.remove(key) != null) {
        await backend.releaseAgent(spec);
      }
    }
    _budgetFlagged.remove(agentId);
    _logger.logDebug('Agent "$agentId" unregistered.');
    _events.add(AgentUnregisteredEvent(agentId));
  }

  /// Binds [agentId] to the best backend per the policy.
  ///
  /// [exclude] removes backends from consideration (typically one that just
  /// failed mid-run; pass the previous [RoutedAgent.backendId]).
  Future<RoutedAgent> resolve(
    String agentId, {
    Set<String> exclude = const {},
  }) async {
    final spec = _specs[agentId];
    if (spec == null) {
      throw ArgumentError('unknown agent "$agentId"');
    }

    final RoutingDecision decision;
    try {
      decision = await policy.decide(
        spec,
        _backends,
        ledger: ledger,
        exclude: exclude,
      );
    } on NoBackendAvailable catch (e) {
      _logger.logError(
        'No backend available for agent "$agentId": '
        '${e.rejections.join('; ')}.',
      );
      _events.add(RouteFailedEvent(agentId, e.rejections));
      rethrow;
    }

    if (exclude.isNotEmpty) {
      for (final failed in exclude) {
        _logger.logWarning(
          'Agent "$agentId" re-resolved after backend "$failed" failed.',
        );
        _events.add(RouteFallbackEvent(agentId, failed, 're-resolved'));
      }
    }

    final backend = decision.backend;
    final key = _agentKey(agentId, backend.descriptor.id);
    final agent = _builtAgents[key] ??
        await backend.buildAgent(
          spec,
          wrapClient: (inner) => MeteringChatClient(
            inner,
            onUsage: (usage) => _recordUsage(spec, backend, usage),
          ),
        );
    _builtAgents[key] = agent;

    _logger.logInformation(
      'Agent "$agentId" routed to backend "${backend.descriptor.id}": '
      '${decision.rationale}.',
    );
    _events.add(RouteResolvedEvent(agentId, decision));
    return RoutedAgent(spec: spec, decision: decision, agent: agent);
  }

  void _recordUsage(
    RoutedAgentSpec spec,
    AgentBackend backend,
    UsageDetails usage,
  ) {
    final backendId = backend.descriptor.id;
    final costUsd = ledger.record(
      agentId: spec.id,
      backendId: backendId,
      usage: usage,
      cost: backend.descriptor.cost,
    );
    _events.add(UsageRecordedEvent(
      agentId: spec.id,
      backendId: backendId,
      usage: usage,
      costUsd: costUsd,
    ));

    final budget = spec.budgetUsd;
    if (budget != null && !_budgetFlagged.contains(spec.id)) {
      final spent = ledger.spentUsd(agentId: spec.id);
      if (spent >= budget) {
        _budgetFlagged.add(spec.id);
        _logger.logWarning(
          'Agent "${spec.id}" exhausted its budget: spent '
          '\$${spent.toStringAsFixed(4)} of \$${budget.toStringAsFixed(2)}.',
        );
        _events.add(BudgetExhaustedEvent(spec.id, spent, budget));
      }
    }
  }

  String _agentKey(String agentId, String backendId) =>
      '$agentId::$backendId';

  Future<void> dispose() async {
    await _events.close();
  }
}
