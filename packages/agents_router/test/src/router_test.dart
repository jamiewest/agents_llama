import 'package:agents_router/agents_router.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/logging.dart';
import 'package:extensions/system.dart' show Disposable;
import 'package:flutter_test/flutter_test.dart';

import 'policy_test.dart' show FakeBackend, FakeChatClient, descriptor;

/// Captures every formatted message written through the factory, so tests
/// can assert on the router's logging without a real sink.
final class CapturingLoggerProvider implements LoggerProvider {
  final List<String> messages = [];

  @override
  Logger createLogger(String categoryName) =>
      _CapturingLogger(categoryName, messages);

  @override
  void dispose() {}
}

final class _CapturingLogger implements Logger {
  _CapturingLogger(this._category, this._messages);

  final String _category;
  final List<String> _messages;

  @override
  Disposable? beginScope<TState>(TState state) => null;

  @override
  bool isEnabled(LogLevel logLevel) => logLevel != LogLevel.none;

  @override
  void log<TState>({
    required LogLevel logLevel,
    required EventId eventId,
    required TState state,
    Object? error,
    required LogFormatter<TState> formatter,
  }) {
    _messages.add('$_category: ${formatter(state, error)}');
  }
}

void main() {
  test('resolve binds spec to best backend and emits events', () async {
    final router = AgentsRouter();
    final events = <RouterEvent>[];
    final sub = router.events.listen(events.add);

    final local = FakeBackend(
      descriptor('local', locality: DataLocality.onDevice),
    );
    router.registerBackend(local);
    router.registerAgent(const RoutedAgentSpec(id: 'helper'));

    final routed = await router.resolve('helper');
    expect(routed.backendId, 'local');
    expect(routed.agent.name, 'helper');

    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<BackendRegisteredEvent>(), hasLength(1));
    expect(events.whereType<AgentRegisteredEvent>(), hasLength(1));
    expect(events.whereType<RouteResolvedEvent>(), hasLength(1));
    await sub.cancel();
    await router.dispose();
  });

  test('re-resolving to the same backend reuses the built agent', () async {
    final router = AgentsRouter();
    final backend = FakeBackend(descriptor('b'));
    router.registerBackend(backend);
    router.registerAgent(const RoutedAgentSpec(id: 'a'));

    final first = await router.resolve('a');
    final second = await router.resolve('a');
    expect(identical(first.agent, second.agent), isTrue);
    expect(backend.buildCalls, 1);
    await router.dispose();
  });

  test('exclude re-routes to next candidate and emits fallback', () async {
    final router = AgentsRouter();
    router.registerBackend(
      FakeBackend(descriptor('primary', locality: DataLocality.onDevice)),
    );
    router.registerBackend(FakeBackend(descriptor('secondary')));
    router.registerAgent(const RoutedAgentSpec(id: 'a'));

    final events = <RouterEvent>[];
    final sub = router.events.listen(events.add);

    final routed = await router.resolve('a', exclude: {'primary'});
    expect(routed.backendId, 'secondary');

    await Future<void>.delayed(Duration.zero);
    final fallback = events.whereType<RouteFallbackEvent>().single;
    expect(fallback.failedBackendId, 'primary');
    await sub.cancel();
    await router.dispose();
  });

  test('turns through the routed client are metered into the ledger and '
      'exhaust the budget', () async {
    final router = AgentsRouter();
    final inner = FakeChatClient()
      ..usageToReport = UsageDetails(
        inputTokenCount: 100000,
        outputTokenCount: 100000,
      );
    final backend = FakeBackend(
      descriptor(
        'paid',
        cost: const TokenCost(inputPerMillion: 10, outputPerMillion: 10),
      ),
      inner: inner,
    );
    router.registerBackend(backend);
    router.registerAgent(const RoutedAgentSpec(id: 'a', budgetUsd: 0.5));

    final events = <RouterEvent>[];
    final sub = router.events.listen(events.add);

    await router.resolve('a');
    // Drive one turn through the exact client the router wrapped.
    await backend.wrappedClient!.getResponse(
      messages: [ChatMessage.fromText(ChatRole.user, 'hi')],
    );

    // 100k in + 100k out at $10/M each = $2.00.
    expect(router.ledger.spentUsd(agentId: 'a'), closeTo(2.0, 1e-9));
    expect(router.ledger.totals(agentId: 'a').responses, 1);

    await Future<void>.delayed(Duration.zero);
    final usageEvent = events.whereType<UsageRecordedEvent>().single;
    expect(usageEvent.backendId, 'paid');
    expect(usageEvent.costUsd, closeTo(2.0, 1e-9));
    final exhausted = events.whereType<BudgetExhaustedEvent>().single;
    expect(exhausted.budgetUsd, 0.5);

    // Next resolve must reject the paid backend (no free alternative).
    await expectLater(
      router.resolve('a'),
      throwsA(isA<NoBackendAvailable>()),
    );
    await sub.cancel();
    await router.dispose();
  });

  test('streaming turns are metered too', () async {
    final router = AgentsRouter();
    final inner = FakeChatClient()
      ..usageToReport = UsageDetails(
        inputTokenCount: 10,
        outputTokenCount: 5,
      );
    final backend = FakeBackend(descriptor('b'), inner: inner);
    router.registerBackend(backend);
    router.registerAgent(const RoutedAgentSpec(id: 'a'));
    await router.resolve('a');

    await backend.wrappedClient!
        .getStreamingResponse(
          messages: [ChatMessage.fromText(ChatRole.user, 'hi')],
        )
        .drain<void>();

    final totals = router.ledger.totals(agentId: 'a');
    expect(totals.usage.inputTokenCount, 10);
    expect(totals.usage.outputTokenCount, 5);
    await router.dispose();
  });

  test('router logs through a supplied LoggerFactory', () async {
    final provider = CapturingLoggerProvider();
    final router = AgentsRouter(
      loggerFactory: LoggerFactory([provider]),
    );
    router.registerBackend(
      FakeBackend(descriptor('local', locality: DataLocality.onDevice)),
    );
    router.registerAgent(const RoutedAgentSpec(id: 'helper'));
    await router.resolve('helper');

    expect(
      provider.messages,
      contains(
        matches(
          RegExp('AgentsRouter: .*"helper" routed to backend "local"'),
        ),
      ),
    );
    await router.dispose();
  });

  test('unknown agent id throws', () async {
    final router = AgentsRouter();
    expect(() => router.resolve('nope'), throwsArgumentError);
    await router.dispose();
  });

  test('duplicate registrations throw', () async {
    final router = AgentsRouter();
    router.registerBackend(FakeBackend(descriptor('b')));
    expect(
      () => router.registerBackend(FakeBackend(descriptor('b'))),
      throwsArgumentError,
    );
    router.registerAgent(const RoutedAgentSpec(id: 'a'));
    expect(
      () => router.registerAgent(const RoutedAgentSpec(id: 'a')),
      throwsArgumentError,
    );
    await router.dispose();
  });
}
