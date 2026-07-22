/// In-process [DevHost] binding over an [AgentsRouter].
library;

import 'dart:async';

import 'package:agents/agents.dart';
import 'package:agents_router/agents_router.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';

import 'dev_host.dart';

/// Hosts the dev UI against a router living in the same process — the
/// launch-time equivalent of Microsoft DevUI's `serve(entities: [...])`.
final class InProcessDevHost extends DevHost {
  InProcessDevHost(this.router, {LoggerFactory? loggerFactory})
      : _logger = (loggerFactory ?? NullLoggerFactory.instance)
            .createLogger('InProcessDevHost') {
    _routerSubscription = router.events.listen(_onRouterEvent);
  }

  final AgentsRouter router;
  final Logger _logger;

  final _log = StreamController<DevHostLogEntry>.broadcast();
  final Map<String, _ConversationState> _conversations = {};
  final Map<String, String> _placements = {};
  late final StreamSubscription<RouterEvent> _routerSubscription;

  @override
  Stream<DevHostLogEntry> get log => _log.stream;

  @override
  Future<List<DevEntityInfo>> entities() async {
    return [
      for (final spec in router.agentSpecs)
        DevEntityInfo(
          id: spec.id,
          name: spec.name ?? spec.id,
          description: spec.description,
          instructions: spec.instructions,
          tools: [
            for (final tool in spec.tools ?? const <AITool>[]) tool.name,
          ],
          backendId: _placements[spec.id],
          backendName: _backendName(_placements[spec.id]),
          localityName: _backendLocality(_placements[spec.id]),
          isFree: _backendIsFree(_placements[spec.id]),
        ),
    ];
  }

  @override
  Stream<DevRunEvent> run({
    required String entityId,
    required String conversationId,
    required String message,
  }) async* {
    var sequence = 0;
    DevRunEvent stamp(
      DevRunEvent Function(int sequence) build,
    ) =>
        build(sequence++);

    try {
      _logger.logDebug(
        'Run started for "$entityId" (conversation $conversationId).',
      );
      final routed = await router.resolve(entityId);
      _placements[entityId] = routed.backendId;
      final conversation = await _conversationFor(routed, conversationId);

      yield stamp((s) => RunStartedEvent(
            entityId: entityId,
            conversationId: conversationId,
            sequence: s,
            backendId: routed.backendId,
            rationale: routed.decision.rationale,
          ));

      final buffer = StringBuffer();
      await for (final update in routed.agent.runStreaming(
        conversation.session,
        null,
        message: message,
      )) {
        for (final content in update.contents) {
          final event = _eventForContent(
            content,
            entityId: entityId,
            conversationId: conversationId,
            nextSequence: () => sequence++,
          );
          if (event != null) {
            if (event is TextDeltaEvent) buffer.write(event.text);
            yield event;
          }
        }
      }

      yield stamp((s) => RunCompletedEvent(
            entityId: entityId,
            conversationId: conversationId,
            sequence: s,
            text: buffer.toString(),
          ));
    } on Object catch (error) {
      _logger.logError(
        'Run failed for "$entityId" (conversation $conversationId).',
        error: error,
      );
      yield stamp((s) => RunFailedEvent(
            entityId: entityId,
            conversationId: conversationId,
            sequence: s,
            error: error,
          ));
    }
  }

  @override
  DevUsageSummary usageFor(String entityId) {
    final totals = router.ledger.totals(agentId: entityId);
    return DevUsageSummary(
      inputTokens: totals.usage.inputTokenCount ?? 0,
      outputTokens: totals.usage.outputTokenCount ?? 0,
      costUsd: totals.costUsd,
      responses: totals.responses,
    );
  }

  @override
  Future<void> dispose() async {
    await _routerSubscription.cancel();
    await _log.close();
  }

  /// Sessions are backend-specific; a re-route to a different backend starts
  /// the conversation state over (documented router behavior).
  Future<_ConversationState> _conversationFor(
    RoutedAgent routed,
    String conversationId,
  ) async {
    final key = '${routed.spec.id}::$conversationId';
    final existing = _conversations[key];
    if (existing != null && existing.backendId == routed.backendId) {
      return existing;
    }
    final state = _ConversationState(
      backendId: routed.backendId,
      session: await routed.agent.createSession(),
    );
    _conversations[key] = state;
    return state;
  }

  DevRunEvent? _eventForContent(
    AIContent content, {
    required String entityId,
    required String conversationId,
    required int Function() nextSequence,
  }) {
    switch (content) {
      case TextReasoningContent():
        return ReasoningDeltaEvent(
          entityId: entityId,
          conversationId: conversationId,
          sequence: nextSequence(),
          text: content.text,
        );
      case TextContent():
        return TextDeltaEvent(
          entityId: entityId,
          conversationId: conversationId,
          sequence: nextSequence(),
          text: content.text,
        );
      case FunctionCallContent():
        return FunctionCallEvent(
          entityId: entityId,
          conversationId: conversationId,
          sequence: nextSequence(),
          callId: content.callId,
          name: content.name,
          arguments: content.arguments,
        );
      case FunctionResultContent():
        return FunctionResultEvent(
          entityId: entityId,
          conversationId: conversationId,
          sequence: nextSequence(),
          callId: content.callId,
          result: content.result,
          error: content.exception,
        );
      case UsageContent():
        return UsageSampleEvent(
          entityId: entityId,
          conversationId: conversationId,
          sequence: nextSequence(),
          inputTokens: content.details.inputTokenCount,
          outputTokens: content.details.outputTokenCount,
        );
      default:
        return null;
    }
  }

  void _onRouterEvent(RouterEvent event) {
    final entry = switch (event) {
      BackendRegisteredEvent(:final descriptor) => DevHostLogEntry(
          category: 'backend.registered',
          summary: descriptor.displayName ?? descriptor.id,
          detail: '${descriptor.kind.name}, ${descriptor.locality.name}',
        ),
      AgentRegisteredEvent(:final agentId) => DevHostLogEntry(
          category: 'agent.registered',
          summary: agentId,
          entityId: agentId,
        ),
      AgentUnregisteredEvent(:final agentId) => DevHostLogEntry(
          category: 'agent.unregistered',
          summary: agentId,
          entityId: agentId,
        ),
      RouteResolvedEvent(:final agentId, :final decision) => DevHostLogEntry(
          category: 'route.resolved',
          summary: decision.rationale,
          detail: decision.rejections.isEmpty
              ? null
              : 'rejected: ${decision.rejections.join('; ')}',
          entityId: agentId,
        ),
      RouteFallbackEvent(:final agentId, :final failedBackendId) =>
        DevHostLogEntry(
          category: 'route.fallback',
          summary: 'fell back off $failedBackendId',
          entityId: agentId,
        ),
      RouteFailedEvent(:final agentId, :final rejections) => DevHostLogEntry(
          category: 'route.failed',
          summary: 'no backend available',
          detail: rejections.join('; '),
          entityId: agentId,
        ),
      UsageRecordedEvent(
        :final agentId,
        :final backendId,
        :final usage,
        :final costUsd,
      ) =>
        DevHostLogEntry(
          category: 'usage.recorded',
          summary: '${usage.inputTokenCount ?? 0} in / '
              '${usage.outputTokenCount ?? 0} out on $backendId'
              '${costUsd > 0 ? ' (\$${costUsd.toStringAsFixed(4)})' : ''}',
          entityId: agentId,
        ),
      BudgetExhaustedEvent(:final agentId, :final spentUsd, :final budgetUsd) =>
        DevHostLogEntry(
          category: 'budget.exhausted',
          summary: 'spent \$${spentUsd.toStringAsFixed(4)} of '
              '\$${budgetUsd.toStringAsFixed(2)} — paid backends disabled',
          entityId: agentId,
        ),
    };
    if (!_log.isClosed) _log.add(entry);
  }

  String? _backendName(String? backendId) =>
      _descriptor(backendId)?.displayName ?? backendId;

  String? _backendLocality(String? backendId) =>
      _descriptor(backendId)?.locality.name;

  bool _backendIsFree(String? backendId) =>
      _descriptor(backendId)?.cost.isFree ?? true;

  BackendDescriptor? _descriptor(String? backendId) {
    if (backendId == null) return null;
    for (final backend in router.backends) {
      if (backend.descriptor.id == backendId) return backend.descriptor;
    }
    return null;
  }
}

final class _ConversationState {
  _ConversationState({required this.backendId, required this.session});

  final String backendId;
  final AgentSession session;
}
