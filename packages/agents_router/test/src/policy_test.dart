import 'package:agents/agents.dart';
import 'package:agents_router/agents_router.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/system.dart';
import 'package:flutter_test/flutter_test.dart';

/// Backend double: descriptor-driven, availability scriptable, builds a
/// [ChatClientAgent] over a canned client.
final class FakeBackend extends AgentBackend {
  FakeBackend(this.descriptor, {this.available = true, ChatClient? inner})
      : inner = inner ?? FakeChatClient();

  @override
  final BackendDescriptor descriptor;

  final ChatClient inner;
  bool available;
  int buildCalls = 0;

  /// The metered client the router wrapped around [inner], captured so
  /// tests can drive a turn through the exact seam the router installed.
  ChatClient? wrappedClient;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  }) async {
    buildCalls++;
    wrappedClient = wrapClient(inner);
    return ChatClientAgent(
      wrappedClient!,
      options: ChatClientAgentOptions()..name = spec.id,
    );
  }

  @override
  Future<void> releaseAgent(RoutedAgentSpec spec) async {}
}

final class FakeChatClient implements ChatClient {
  UsageDetails? usageToReport;

  @override
  Future<ChatResponse> getResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async => ChatResponse(
        messages: [ChatMessage.fromText(ChatRole.assistant, 'ok')],
        usage: usageToReport,
      );

  @override
  Stream<ChatResponseUpdate> getStreamingResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async* {
    yield ChatResponseUpdate(
      role: ChatRole.assistant,
      contents: [TextContent('ok')],
      usage: usageToReport,
    );
  }

  @override
  T? getService<T>({Object? key}) => null;

  @override
  void dispose() {}
}

BackendDescriptor descriptor(
  String id, {
  BackendKind kind = BackendKind.api,
  Set<AgentCapability> caps = const {
    AgentCapability.textGeneration,
    AgentCapability.streaming,
  },
  int? maxContextTokens,
  TokenCost cost = TokenCost.free,
  DataLocality locality = DataLocality.cloud,
}) =>
    BackendDescriptor(
      id: id,
      kind: kind,
      capabilities: CapabilitySet(caps, maxContextTokens: maxContextTokens),
      cost: cost,
      locality: locality,
    );

void main() {
  const policy = RoutingPolicy();

  Future<RoutingDecision> decide(
    RoutedAgentSpec spec,
    List<AgentBackend> backends, {
    UsageLedger? ledger,
  }) =>
      policy.decide(spec, backends, ledger: ledger ?? UsageLedger());

  test('filters backends missing required capabilities', () async {
    final textOnly = FakeBackend(descriptor('text-only'));
    final vision = FakeBackend(descriptor('vision', caps: {
      AgentCapability.textGeneration,
      AgentCapability.streaming,
      AgentCapability.vision,
    }));

    final decision = await decide(
      const RoutedAgentSpec(
        id: 'a',
        requirements: CapabilityRequirements(
          required: {AgentCapability.vision},
        ),
      ),
      [textOnly, vision],
    );

    expect(decision.backend.descriptor.id, 'vision');
    expect(
      decision.rejections.single.reason,
      RejectionReason.missingCapability,
    );
  });

  test('filters backends with too-small declared context', () async {
    final small = FakeBackend(descriptor('small', maxContextTokens: 4096));
    final big = FakeBackend(descriptor('big', maxContextTokens: 131072));

    final decision = await decide(
      const RoutedAgentSpec(
        id: 'a',
        requirements: CapabilityRequirements(minContextTokens: 32768),
      ),
      [small, big],
    );

    expect(decision.backend.descriptor.id, 'big');
  });

  test('undeclared context window is not rejected', () async {
    final unknown = FakeBackend(descriptor('unknown'));
    final decision = await decide(
      const RoutedAgentSpec(
        id: 'a',
        requirements: CapabilityRequirements(minContextTokens: 32768),
      ),
      [unknown],
    );
    expect(decision.backend.descriptor.id, 'unknown');
  });

  test('locality: onDevice agent never routes to cloud', () async {
    final cloud = FakeBackend(descriptor('cloud'));
    final local = FakeBackend(
      descriptor('local', locality: DataLocality.onDevice),
    );

    final decision = await decide(
      const RoutedAgentSpec(id: 'a', maxLocality: DataLocality.onDevice),
      [cloud, local],
    );

    expect(decision.backend.descriptor.id, 'local');
    expect(
      decision.rejections.single.reason,
      RejectionReason.localityViolation,
    );
  });

  test('ranks cheaper backend first, free wins over paid', () async {
    final paid = FakeBackend(descriptor(
      'paid',
      cost: const TokenCost(inputPerMillion: 3, outputPerMillion: 15),
    ));
    final free = FakeBackend(
      descriptor('free', locality: DataLocality.onDevice),
    );

    final decision = await decide(
      const RoutedAgentSpec(id: 'a'),
      [paid, free],
    );
    expect(decision.backend.descriptor.id, 'free');
  });

  test('spec preference outranks cost', () async {
    final paid = FakeBackend(descriptor(
      'paid',
      cost: const TokenCost(inputPerMillion: 3, outputPerMillion: 15),
    ));
    final free = FakeBackend(descriptor('free'));

    final decision = await decide(
      const RoutedAgentSpec(id: 'a', preferredBackendIds: ['paid']),
      [free, paid],
    );
    expect(decision.backend.descriptor.id, 'paid');
  });

  test('budget exhaustion rejects paid backends but keeps free ones',
      () async {
    final ledger = UsageLedger();
    const paidCost = TokenCost(inputPerMillion: 10, outputPerMillion: 10);
    ledger.record(
      agentId: 'a',
      backendId: 'paid',
      usage: UsageDetails(inputTokenCount: 500000, outputTokenCount: 500000),
      cost: paidCost,
    );

    final paid = FakeBackend(descriptor('paid', cost: paidCost));
    final free = FakeBackend(descriptor('free'));

    final decision = await decide(
      const RoutedAgentSpec(id: 'a', budgetUsd: 5, preferredBackendIds: [
        'paid',
      ]),
      [paid, free],
      ledger: ledger,
    );

    expect(decision.backend.descriptor.id, 'free');
    expect(
      decision.rejections.single.reason,
      RejectionReason.budgetExhausted,
    );
  });

  test('unavailable backend falls through to next candidate', () async {
    final down = FakeBackend(
      descriptor('down', locality: DataLocality.onDevice),
      available: false,
    );
    final up = FakeBackend(descriptor('up'));

    final decision = await decide(const RoutedAgentSpec(id: 'a'), [down, up]);

    expect(decision.backend.descriptor.id, 'up');
    expect(decision.rejections.single.reason, RejectionReason.unavailable);
  });

  test('no candidate at all throws NoBackendAvailable with reasons',
      () async {
    final down = FakeBackend(descriptor('down'), available: false);

    expect(
      () => decide(const RoutedAgentSpec(id: 'a'), [down]),
      throwsA(isA<NoBackendAvailable>()),
    );
  });
}
