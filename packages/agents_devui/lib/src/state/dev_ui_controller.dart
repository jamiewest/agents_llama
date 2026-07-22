/// App state for the dev UI: entities, transcripts, and the event log.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../host/dev_host.dart';

/// One rendered chat bubble.
final class DevTranscriptMessage {
  DevTranscriptMessage.user(this.text)
      : isUser = true,
        isStreaming = false,
        error = null;

  DevTranscriptMessage.assistant({
    this.text = '',
    this.isStreaming = true,
    this.error,
  }) : isUser = false;

  final bool isUser;
  String text;
  bool isStreaming;
  Object? error;
}

/// A single conversation with one entity.
final class DevConversation {
  DevConversation(this.entityId);

  final String entityId;
  final String conversationId =
      'conv-${DateTime.now().microsecondsSinceEpoch}';
  final List<DevTranscriptMessage> messages = [];
  bool running = false;
}

/// A row in the Events tab: either a run event or a host log entry.
final class DevLogRow {
  DevLogRow.run(DevRunEvent this.runEvent)
      : hostEntry = null,
        timestamp = DateTime.now();

  DevLogRow.host(DevHostLogEntry this.hostEntry)
      : runEvent = null,
        timestamp = DateTime.now();

  final DevRunEvent? runEvent;
  final DevHostLogEntry? hostEntry;
  final DateTime timestamp;

  String get category => runEvent?.type ?? hostEntry!.category;

  String? get entityId => runEvent?.entityId ?? hostEntry?.entityId;

  String get summary {
    final run = runEvent;
    if (run == null) return hostEntry!.summary;
    return switch (run) {
      RunStartedEvent(:final rationale) => rationale ?? 'run started',
      TextDeltaEvent(:final text) => text,
      ReasoningDeltaEvent(:final text) => text,
      FunctionCallEvent(:final name, :final arguments) =>
        '$name(${arguments ?? ''})',
      FunctionResultEvent(:final result, :final error) =>
        error != null ? 'error: $error' : '${result ?? ''}',
      UsageSampleEvent(:final inputTokens, :final outputTokens) =>
        '${inputTokens ?? 0} in / ${outputTokens ?? 0} out',
      RunCompletedEvent(:final text) =>
        '${text.length} chars',
      RunFailedEvent(:final error) => '$error',
    };
  }
}

/// Drives every screen; owned by the app widget and passed down.
final class DevUiController extends ChangeNotifier {
  DevUiController(this.host, {this.maxLogRows = 500}) {
    _logSubscription = host.log.listen((entry) {
      _appendLog(DevLogRow.host(entry));
    });
    _loadEntities();
  }

  final DevHost host;
  final int maxLogRows;

  List<DevEntityInfo> _entities = const [];
  final Map<String, DevConversation> _conversations = {};
  final List<DevLogRow> _eventLog = [];
  StreamSubscription<DevHostLogEntry>? _logSubscription;

  List<DevEntityInfo> get entities => _entities;
  List<DevLogRow> get eventLog => List.unmodifiable(_eventLog);

  DevEntityInfo? entity(String id) {
    for (final entity in _entities) {
      if (entity.id == id) return entity;
    }
    return null;
  }

  DevConversation conversationFor(String entityId) =>
      _conversations.putIfAbsent(entityId, () => DevConversation(entityId));

  DevUsageSummary usageFor(String entityId) => host.usageFor(entityId);

  Future<void> refreshEntities() => _loadEntities();

  /// Sends one user turn and streams the assistant reply into the
  /// transcript.
  Future<void> send(String entityId, String text) async {
    final conversation = conversationFor(entityId);
    if (conversation.running || text.trim().isEmpty) return;

    conversation.messages.add(DevTranscriptMessage.user(text));
    final reply = DevTranscriptMessage.assistant();
    conversation.messages.add(reply);
    conversation.running = true;
    notifyListeners();

    try {
      await for (final event in host.run(
        entityId: entityId,
        conversationId: conversation.conversationId,
        message: text,
      )) {
        _appendLog(DevLogRow.run(event));
        switch (event) {
          case TextDeltaEvent(:final text):
            reply.text += text;
          case RunCompletedEvent():
            reply.isStreaming = false;
          case RunFailedEvent(:final error):
            reply.isStreaming = false;
            reply.error = error;
          default:
            break;
        }
        notifyListeners();
      }
    } finally {
      reply.isStreaming = false;
      conversation.running = false;
      await _loadEntities();
    }
  }

  Future<void> _loadEntities() async {
    _entities = await host.entities();
    notifyListeners();
  }

  void _appendLog(DevLogRow row) {
    _eventLog.add(row);
    if (_eventLog.length > maxLogRows) {
      _eventLog.removeRange(0, _eventLog.length - maxLogRows);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _logSubscription?.cancel();
    super.dispose();
  }
}
