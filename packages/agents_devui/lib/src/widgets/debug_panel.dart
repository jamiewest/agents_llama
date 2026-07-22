/// Debug panel: Events / Usage / Tools tabs (mirrors Microsoft DevUI's
/// Events / Traces / Tools, with Traces replaced by token usage until an
/// OpenTelemetry pipeline exists in this stack).
library;

import 'package:flutter/material.dart';

import '../host/dev_host.dart';
import '../state/dev_ui_controller.dart';

class DebugPanel extends StatelessWidget {
  const DebugPanel({
    super.key,
    required this.controller,
    required this.entityId,
  });

  final DevUiController controller;
  final String entityId;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Events'),
              Tab(text: 'Usage'),
              Tab(text: 'Tools'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                EventList(controller: controller, entityId: entityId),
                UsageView(controller: controller, entityId: entityId),
                ToolList(controller: controller, entityId: entityId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class EventList extends StatelessWidget {
  const EventList({
    super.key,
    required this.controller,
    required this.entityId,
  });

  final DevUiController controller;
  final String entityId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final rows = controller.eventLog
            .where((row) => row.entityId == null || row.entityId == entityId)
            .where((row) => row.runEvent is! TextDeltaEvent)
            .toList()
            .reversed
            .toList();
        if (rows.isEmpty) {
          return const _PanelEmpty(text: 'No events yet.');
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: rows.length,
          itemBuilder: (context, index) => _EventTile(row: rows[index]),
        );
      },
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.row});

  final DevLogRow row;

  IconData get _icon => switch (row.category) {
        'run.started' => Icons.play_arrow_outlined,
        'run.completed' => Icons.check_circle_outline,
        'run.failed' || 'route.failed' => Icons.error_outline,
        'function_call' => Icons.build_outlined,
        'function_result.complete' => Icons.playlist_add_check_outlined,
        'usage.complete' || 'usage.recorded' => Icons.numbers_outlined,
        'route.resolved' => Icons.alt_route_outlined,
        'route.fallback' => Icons.turn_slight_right_outlined,
        'budget.exhausted' => Icons.money_off_outlined,
        'backend.registered' => Icons.dns_outlined,
        _ => Icons.bolt_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final detail = row.hostEntry?.detail;
    return ListTile(
      dense: true,
      leading: Icon(_icon, size: 18, color: scheme.onSurfaceVariant),
      title: Text(
        row.category,
        style: text.labelMedium?.copyWith(
          fontFamily: 'monospace',
          color: scheme.primary,
        ),
      ),
      subtitle: Text(
        detail == null ? row.summary : '${row.summary}\n$detail',
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: text.bodySmall,
      ),
    );
  }
}

class UsageView extends StatelessWidget {
  const UsageView({
    super.key,
    required this.controller,
    required this.entityId,
  });

  final DevUiController controller;
  final String entityId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final usage = controller.usageFor(entityId);
        if (usage.responses == 0) {
          return const _PanelEmpty(text: 'No metered turns yet.');
        }
        final total = usage.inputTokens + usage.outputTokens;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _StatRow(label: 'Turns', value: '${usage.responses}'),
            _StatRow(
              label: 'Input tokens',
              value: '${usage.inputTokens}',
            ),
            _StatRow(
              label: 'Output tokens',
              value: '${usage.outputTokens}',
            ),
            _StatRow(
              label: 'Cost',
              value: usage.costUsd == 0
                  ? 'free (local)'
                  : '\$${usage.costUsd.toStringAsFixed(4)}',
            ),
            const SizedBox(height: 16),
            if (total > 0)
              _TokenSplitBar(
                inputTokens: usage.inputTokens,
                outputTokens: usage.outputTokens,
              ),
          ],
        );
      },
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: text.bodyMedium),
          Text(
            value,
            style: text.titleMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}

class _TokenSplitBar extends StatelessWidget {
  const _TokenSplitBar({
    required this.inputTokens,
    required this.outputTokens,
  });

  final int inputTokens;
  final int outputTokens;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = inputTokens + outputTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Input vs output',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              children: [
                if (inputTokens > 0)
                  Expanded(
                    flex: inputTokens,
                    child: ColoredBox(color: scheme.primary),
                  ),
                if (outputTokens > 0)
                  Expanded(
                    flex: outputTokens,
                    child: ColoredBox(color: scheme.tertiary),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${(inputTokens * 100 / total).round()}% in · '
          '${(outputTokens * 100 / total).round()}% out',
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    );
  }
}

class ToolList extends StatelessWidget {
  const ToolList({
    super.key,
    required this.controller,
    required this.entityId,
  });

  final DevUiController controller;
  final String entityId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final entity = controller.entity(entityId);
        final tools = entity?.tools ?? const <String>[];
        if (tools.isEmpty) {
          return const _PanelEmpty(text: 'This agent carries no tools.');
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: tools.length,
          itemBuilder: (context, index) => ListTile(
            dense: true,
            leading: const Icon(Icons.build_outlined, size: 18),
            title: Text(
              tools[index],
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
        );
      },
    );
  }
}

class _PanelEmpty extends StatelessWidget {
  const _PanelEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
