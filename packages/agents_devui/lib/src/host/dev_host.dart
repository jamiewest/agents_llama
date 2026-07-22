/// Transport-agnostic contract between the dev UI and whatever hosts the
/// agents.
///
/// Modeled on Microsoft Agent Framework DevUI's entity/event schema so a
/// later HTTP/SSE binding (OpenAI Responses-style) can implement the same
/// interface and let the UI attach to a remote app. V1 ships the in-process
/// binding over an `AgentsRouter`.
library;

/// Metadata describing one runnable entity (an agent) to the UI.
final class DevEntityInfo {
  const DevEntityInfo({
    required this.id,
    required this.name,
    this.description,
    this.instructions,
    this.tools = const [],
    this.backendId,
    this.backendName,
    this.localityName,
    this.isFree = true,
  });

  final String id;
  final String name;
  final String? description;
  final String? instructions;

  /// Tool names the agent carries (display only).
  final List<String> tools;

  /// Where the router currently places the agent, when known.
  final String? backendId;
  final String? backendName;
  final String? localityName;

  /// Whether the current placement has zero marginal token cost.
  final bool isFree;
}

/// One event in a run's stream. Every event carries the entity and
/// conversation it belongs to plus a monotonic [sequence].
sealed class DevRunEvent {
  const DevRunEvent({
    required this.entityId,
    required this.conversationId,
    required this.sequence,
  });

  final String entityId;
  final String conversationId;
  final int sequence;

  /// Short type tag for the Events tab (mirrors DevUI's `type` field).
  String get type;
}

final class RunStartedEvent extends DevRunEvent {
  const RunStartedEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    this.backendId,
    this.rationale,
  });

  /// The backend the router chose for this run.
  final String? backendId;

  /// The router's one-line routing rationale.
  final String? rationale;

  @override
  String get type => 'run.started';
}

final class TextDeltaEvent extends DevRunEvent {
  const TextDeltaEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.text,
  });

  final String text;

  @override
  String get type => 'output_text.delta';
}

final class ReasoningDeltaEvent extends DevRunEvent {
  const ReasoningDeltaEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.text,
  });

  final String text;

  @override
  String get type => 'reasoning_text.delta';
}

final class FunctionCallEvent extends DevRunEvent {
  const FunctionCallEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.callId,
    required this.name,
    this.arguments,
  });

  final String callId;
  final String name;
  final Object? arguments;

  @override
  String get type => 'function_call';
}

final class FunctionResultEvent extends DevRunEvent {
  const FunctionResultEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.callId,
    this.result,
    this.error,
  });

  final String callId;
  final Object? result;
  final Object? error;

  @override
  String get type => 'function_result.complete';
}

final class UsageSampleEvent extends DevRunEvent {
  const UsageSampleEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    this.inputTokens,
    this.outputTokens,
    this.costUsd,
  });

  final int? inputTokens;
  final int? outputTokens;
  final double? costUsd;

  @override
  String get type => 'usage.complete';
}

final class RunCompletedEvent extends DevRunEvent {
  const RunCompletedEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.text,
  });

  /// The full assistant text of the completed turn.
  final String text;

  @override
  String get type => 'run.completed';
}

final class RunFailedEvent extends DevRunEvent {
  const RunFailedEvent({
    required super.entityId,
    required super.conversationId,
    required super.sequence,
    required this.error,
  });

  final Object error;

  @override
  String get type => 'run.failed';
}

/// Host-level happenings outside any single run (routing decisions, backend
/// registrations, budget exhaustion). Rendered in the Events tab alongside
/// run events.
final class DevHostLogEntry {
  const DevHostLogEntry({
    required this.category,
    required this.summary,
    this.detail,
    this.entityId,
  });

  /// Short kebab-ish tag, e.g. `route.resolved`, `budget.exhausted`.
  final String category;
  final String summary;
  final String? detail;
  final String? entityId;
}

/// Per-entity usage rollup for the Usage tab.
final class DevUsageSummary {
  const DevUsageSummary({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.costUsd = 0,
    this.responses = 0,
  });

  final int inputTokens;
  final int outputTokens;
  final double costUsd;
  final int responses;
}

/// What the dev UI needs from an agent host.
abstract class DevHost {
  /// The runnable entities, in registration order.
  Future<List<DevEntityInfo>> entities();

  /// Runs one turn of [entityId] in [conversationId] with the user
  /// [message]; the stream closes after a terminal
  /// [RunCompletedEvent]/[RunFailedEvent].
  Stream<DevRunEvent> run({
    required String entityId,
    required String conversationId,
    required String message,
  });

  /// Host-level log entries (routing, budgets, registrations).
  Stream<DevHostLogEntry> get log;

  /// Cumulative usage for [entityId], when the host meters it.
  DevUsageSummary usageFor(String entityId);

  /// Releases host resources owned by this binding.
  Future<void> dispose();
}
