/// Usage-metering decorator applied to every backend chat client.
library;

import 'package:extensions/ai.dart';
import 'package:extensions/system.dart';

/// Reports each response's [UsageDetails] to [onUsage].
///
/// Non-streaming responses report `response.usage`; streaming responses
/// report every update carrying usage (llama and OpenAI-compatible backends
/// attach it to the final update only, so this yields one sample per turn).
final class MeteringChatClient extends DelegatingChatClient {
  MeteringChatClient(super.innerClient, {required this.onUsage});

  final void Function(UsageDetails usage) onUsage;

  @override
  Future<ChatResponse> getResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async {
    final response = await innerClient.getResponse(
      messages: messages,
      options: options,
      cancellationToken: cancellationToken,
    );
    final usage = response.usage;
    if (usage != null) onUsage(usage);
    return response;
  }

  @override
  Stream<ChatResponseUpdate> getStreamingResponse({
    required Iterable<ChatMessage> messages,
    ChatOptions? options,
    CancellationToken? cancellationToken,
  }) async* {
    await for (final update in innerClient.getStreamingResponse(
      messages: messages,
      options: options,
      cancellationToken: cancellationToken,
    )) {
      final usage = update.usage;
      if (usage != null) onUsage(usage);
      yield update;
    }
  }
}
