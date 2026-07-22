/// Insights: per-agent usage/cost rollup and the host event log.
library;

import 'package:flutter/material.dart';

import '../state/dev_ui_controller.dart';
import '../widgets/debug_panel.dart';

class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key, required this.controller});

  final DevUiController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;
        final rows = controller.eventLog.reversed.toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Insights')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Usage by agent', style: text.titleLarge),
              const SizedBox(height: 12),
              if (controller.entities.isEmpty)
                Text(
                  'No agents registered.',
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                )
              else
                for (final entity in controller.entities)
                  _UsageCard(
                    name: entity.name,
                    entityId: entity.id,
                    controller: controller,
                  ),
              const SizedBox(height: 24),
              Text('Host events', style: text.titleLarge),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                Text(
                  'Nothing logged yet.',
                  style: text.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                )
              else
                Card(
                  child: SizedBox(
                    height: 420,
                    child: ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.bolt_outlined,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          title: Text(
                            row.category,
                            style: text.labelMedium?.copyWith(
                              fontFamily: 'monospace',
                              color: scheme.primary,
                            ),
                          ),
                          subtitle: Text(
                            row.summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.name,
    required this.entityId,
    required this.controller,
  });

  final String name;
  final String entityId;
  final DevUiController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SizedBox(
                height: 180,
                child: UsageView(
                  controller: controller,
                  entityId: entityId,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
