import 'package:agents/agents.dart';
import 'package:agents_devui/agents_devui.dart';
import 'package:agents_router/agents_router.dart';
import 'package:extensions/ai.dart';
import 'package:extensions/system.dart';
import 'package:flutter_test/flutter_test.dart';

final class ScriptedChatClient implements ChatClient {
  ScriptedChatClient(this.chunks, {this.usage});

  final List<String> chunks;
  final UsageDetails? usage;

  @override
  Future<ChatResponse> getResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async =>
      ChatResponse(
        messages: [ChatMessage.fromText(ChatRole.assistant, chunks.join())],
        usage: usage,
      );

  @override
  Stream<ChatResponseUpdate> getStreamingResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async* {
    for (final chunk in chunks) {
      yield ChatResponseUpdate(
        role: ChatRole.assistant,
        contents: [TextContent(chunk)],
      );
    }
    yield ChatResponseUpdate(
      role: ChatRole.assistant,
      finishReason: ChatFinishReason.stop,
      usage: usage,
    );
  }

  @override
  T? getService<T>({Object? key}) => null;

  @override
  void dispose() {}
}

final class ScriptedBackend extends AgentBackend {
  ScriptedBackend(this.descriptor, this.client);

  @override
  final BackendDescriptor descriptor;

  final ChatClient client;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AIAgent> buildAgent(
    RoutedAgentSpec spec, {
    required ChatClient Function(ChatClient inner) wrapClient,
  }) async =>
      ChatClientAgent(
        wrapClient(client),
        options: ChatClientAgentOptions()
          ..id = spec.id
          ..name = spec.name ?? spec.id,
      );
}

AgentsRouter buildRouter({List<String> chunks = const ['Hel', 'lo']}) {
  final router = AgentsRouter();
  router.registerBackend(ScriptedBackend(
    const BackendDescriptor(
      id: 'scripted',
      kind: BackendKind.local,
      displayName: 'Scripted',
      capabilities: CapabilitySet({
        AgentCapability.textGeneration,
        AgentCapability.streaming,
      }),
      locality: DataLocality.onDevice,
    ),
    ScriptedChatClient(
      chunks,
      usage: UsageDetails(inputTokenCount: 7, outputTokenCount: 3),
    ),
  ));
  router.registerAgent(const RoutedAgentSpec(
    id: 'helper',
    name: 'Helper',
    description: 'A scripted helper.',
  ));
  return router;
}

void main() {
  test('entities reflect router specs and placement after a run', () async {
    final host = InProcessDevHost(buildRouter());

    var entities = await host.entities();
    expect(entities.single.id, 'helper');
    expect(entities.single.name, 'Helper');
    expect(entities.single.backendId, isNull);

    await host
        .run(entityId: 'helper', conversationId: 'c1', message: 'hi')
        .drain<void>();

    entities = await host.entities();
    expect(entities.single.backendId, 'scripted');
    expect(entities.single.backendName, 'Scripted');
    await host.dispose();
  });

  test('run streams start, deltas, and completion in order', () async {
    final host = InProcessDevHost(buildRouter(chunks: ['a', 'b', 'c']));

    final events = await host
        .run(entityId: 'helper', conversationId: 'c1', message: 'hi')
        .toList();

    expect(events.first, isA<RunStartedEvent>());
    final deltas = events.whereType<TextDeltaEvent>().toList();
    expect(deltas.map((event) => event.text).join(), 'abc');
    final completed = events.last as RunCompletedEvent;
    expect(completed.text, 'abc');
    final sequences = events.map((event) => event.sequence).toList();
    expect(sequences, List.generate(events.length, (index) => index));
    await host.dispose();
  });

  test('metered usage reaches usageFor', () async {
    final host = InProcessDevHost(buildRouter());
    await host
        .run(entityId: 'helper', conversationId: 'c1', message: 'hi')
        .drain<void>();

    final usage = host.usageFor('helper');
    expect(usage.inputTokens, 7);
    expect(usage.outputTokens, 3);
    expect(usage.costUsd, 0);
    expect(usage.responses, 1);
    await host.dispose();
  });

  test('unknown entity yields RunFailedEvent, not a thrown error', () async {
    final host = InProcessDevHost(buildRouter());
    final events = await host
        .run(entityId: 'nope', conversationId: 'c1', message: 'hi')
        .toList();
    expect(events.single, isA<RunFailedEvent>());
    await host.dispose();
  });
}
