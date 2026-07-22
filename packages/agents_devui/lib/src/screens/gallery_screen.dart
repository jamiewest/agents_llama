/// Entity gallery: every registered agent as a tappable card.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/adaptive.dart';
import '../host/dev_host.dart';
import '../state/dev_ui_controller.dart';

class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key, required this.controller});

  final DevUiController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final entities = controller.entities;
        return Scaffold(
          appBar: AppBar(title: const Text('Agents')),
          body: entities.isEmpty
              ? const _EmptyGallery()
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = switch (
                        SizeClass.of(constraints.maxWidth)) {
                      SizeClass.compact => 1,
                      SizeClass.medium => 2,
                      SizeClass.expanded => 3,
                      SizeClass.large => 4,
                      SizeClass.extraLarge => 5,
                    };
                    return GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate:
                          SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                        mainAxisExtent: 172,
                      ),
                      itemCount: entities.length,
                      itemBuilder: (context, index) =>
                          _EntityCard(entity: entities[index]),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _EntityCard extends StatelessWidget {
  const _EntityCard({required this.entity});

  final DevEntityInfo entity;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/agents/${entity.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'entity-avatar-${entity.id}',
                    child: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      child: Text(
                        entity.name.isEmpty
                            ? '?'
                            : entity.name[0].toUpperCase(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      entity.name,
                      style: text.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Text(
                  entity.description ??
                      entity.instructions ??
                      'No description',
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (entity.backendName != null)
                    _InfoChip(
                      icon: entity.isFree
                          ? Icons.memory_outlined
                          : Icons.cloud_outlined,
                      label: entity.backendName!,
                    ),
                  if (entity.tools.isNotEmpty)
                    _InfoChip(
                      icon: Icons.build_outlined,
                      label: '${entity.tools.length} tools',
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyGallery extends StatelessWidget {
  const _EmptyGallery();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.hub_outlined, size: 56, color: scheme.outline),
          const SizedBox(height: 12),
          Text(
            'No agents registered',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Register RoutedAgentSpecs on the router before '
            'launching the dev UI.',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
