/// Chat surface: transcript plus prompt bar for one entity.
library;

import 'package:flutter/material.dart';

import '../state/dev_ui_controller.dart';

class ChatPane extends StatefulWidget {
  const ChatPane({
    super.key,
    required this.controller,
    required this.entityId,
  });

  final DevUiController controller;
  final String entityId;

  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> {
  final _prompt = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _prompt.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _prompt.text.trim();
    if (text.isEmpty) return;
    _prompt.clear();
    await widget.controller.send(widget.entityId, text);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final conversation =
            widget.controller.conversationFor(widget.entityId);
        _scrollToEndSoon();
        return Column(
          children: [
            Expanded(
              child: conversation.messages.isEmpty
                  ? const _EmptyTranscript()
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(16),
                      itemCount: conversation.messages.length,
                      itemBuilder: (context, index) => _MessageBubble(
                        message: conversation.messages[index],
                      ),
                    ),
            ),
            _PromptBar(
              controller: _prompt,
              enabled: !conversation.running,
              onSend: _send,
            ),
          ],
        );
      },
    );
  }

  void _scrollToEndSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    });
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final DevTranscriptMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    final hasError = message.error != null;

    final background = hasError
        ? scheme.errorContainer
        : isUser
            ? scheme.primaryContainer
            : scheme.surfaceContainerHigh;
    final foreground = hasError
        ? scheme.onErrorContainer
        : isUser
            ? scheme.onPrimaryContainer
            : scheme.onSurface;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.92, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          constraints: const BoxConstraints(maxWidth: 640),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(isUser ? 20 : 6),
              bottomRight: Radius.circular(isUser ? 6 : 20),
            ),
          ),
          child: message.isStreaming && message.text.isEmpty
              ? SizedBox(
                  width: 40,
                  height: 18,
                  child: Center(
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                )
              : SelectableText(
                  hasError
                      ? '${message.text}\n⚠ ${message.error}'.trim()
                      : message.text,
                  style: TextStyle(color: foreground, height: 1.45),
                ),
        ),
      ),
    );
  }
}

class _PromptBar extends StatelessWidget {
  const _PromptBar({
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: enabled,
                minLines: 1,
                maxLines: 6,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(
                  hintText: 'Message the agent…',
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedScale(
              scale: enabled ? 1 : 0.85,
              duration: const Duration(milliseconds: 150),
              child: IconButton.filled(
                onPressed: enabled ? onSend : null,
                icon: const Icon(Icons.arrow_upward),
                tooltip: 'Send',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyTranscript extends StatelessWidget {
  const _EmptyTranscript();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Text(
        'Send a message to start the conversation.',
        style: Theme.of(context)
            .textTheme
            .bodyLarge
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}
