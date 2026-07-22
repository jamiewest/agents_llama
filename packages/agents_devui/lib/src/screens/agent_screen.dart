/// Agent workspace: chat surface plus debug panel, adapting from tabbed
/// (compact) to side-by-side (expanded and up).
library;

import 'package:flutter/material.dart';

import '../app/adaptive.dart';
import '../state/dev_ui_controller.dart';
import '../widgets/chat_pane.dart';
import '../widgets/debug_panel.dart';

class AgentScreen extends StatelessWidget {
  const AgentScreen({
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
        final title = entity?.name ?? entityId;
        return LayoutBuilder(
          builder: (context, constraints) {
            final sizeClass = SizeClass.of(constraints.maxWidth);
            final sideBySide = sizeClass != SizeClass.compact &&
                sizeClass != SizeClass.medium;

            final appBar = AppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Hero(
                    tag: 'entity-avatar-$entityId',
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      foregroundColor:
                          Theme.of(context).colorScheme.onPrimaryContainer,
                      child: Text(
                        title.isEmpty ? '?' : title[0].toUpperCase(),
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(title, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
              actions: [
                if (entity?.backendName != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Chip(
                      avatar: Icon(
                        entity!.isFree
                            ? Icons.memory_outlined
                            : Icons.cloud_outlined,
                        size: 16,
                      ),
                      label: Text(entity.backendName!),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            );

            if (sideBySide) {
              final panelWidth = switch (sizeClass) {
                SizeClass.extraLarge => 520.0,
                SizeClass.large => 440.0,
                _ => 380.0,
              };
              return Scaffold(
                appBar: appBar,
                body: Row(
                  children: [
                    Expanded(
                      child: ChatPane(
                        controller: controller,
                        entityId: entityId,
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      width: panelWidth,
                      child: DebugPanel(
                        controller: controller,
                        entityId: entityId,
                      ),
                    ),
                  ],
                ),
              );
            }

            return DefaultTabController(
              length: 2,
              child: Scaffold(
                appBar: AppBar(
                  title: appBar.title,
                  actions: appBar.actions,
                  bottom: const TabBar(
                    tabs: [Tab(text: 'Chat'), Tab(text: 'Debug')],
                  ),
                ),
                body: TabBarView(
                  children: [
                    ChatPane(controller: controller, entityId: entityId),
                    DebugPanel(controller: controller, entityId: entityId),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
