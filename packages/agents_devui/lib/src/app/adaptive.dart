/// Adaptive layout primitives: one shell that rescales from a phone to a
/// projector.
library;

import 'package:flutter/material.dart';

/// Material window-size-class boundaries, plus an extra tier for very large
/// surfaces (TVs, projectors).
enum SizeClass {
  compact,
  medium,
  expanded,
  large,
  extraLarge;

  static SizeClass of(double width) => switch (width) {
        < 600 => SizeClass.compact,
        < 840 => SizeClass.medium,
        < 1200 => SizeClass.expanded,
        < 1800 => SizeClass.large,
        _ => SizeClass.extraLarge,
      };
}

/// One top-level destination in the shell.
final class ShellDestination {
  const ShellDestination({
    required this.route,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final String route;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Scaffold that swaps navigation idiom by width: bottom [NavigationBar]
/// when compact, [NavigationRail] when medium/expanded, extended rail with
/// labels on large surfaces. Content is centered and capped so a projector
/// shows a bigger, not stretched, UI.
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.child,
  });

  final List<ShellDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sizeClass = SizeClass.of(constraints.maxWidth);
        final content = _CenteredContent(sizeClass: sizeClass, child: child);

        if (sizeClass == SizeClass.compact) {
          return Scaffold(
            body: content,
            bottomNavigationBar: NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: onSelect,
              destinations: [
                for (final destination in destinations)
                  NavigationDestination(
                    icon: Icon(destination.icon),
                    selectedIcon: Icon(destination.selectedIcon),
                    label: destination.label,
                  ),
              ],
            ),
          );
        }

        final extended = sizeClass == SizeClass.large ||
            sizeClass == SizeClass.extraLarge;
        return Scaffold(
          body: Row(
            children: [
              NavigationRail(
                selectedIndex: selectedIndex,
                onDestinationSelected: onSelect,
                extended: extended,
                minExtendedWidth: 196,
                labelType: extended
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: _ShellBadge(),
                ),
                destinations: [
                  for (final destination in destinations)
                    NavigationRailDestination(
                      icon: Icon(destination.icon),
                      selectedIcon: Icon(destination.selectedIcon),
                      label: Text(destination.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          ),
        );
      },
    );
  }
}

class _CenteredContent extends StatelessWidget {
  const _CenteredContent({required this.sizeClass, required this.child});

  final SizeClass sizeClass;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (sizeClass != SizeClass.extraLarge) return child;
    // On projector-class surfaces, scale the whole UI up instead of
    // stretching panels across the full width.
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1.15,
      maxScaleFactor: 1.3,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 2000),
          child: child,
        ),
      ),
    );
  }
}

class _ShellBadge extends StatelessWidget {
  const _ShellBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(Icons.hub_outlined, color: scheme.onPrimaryContainer),
      ),
    );
  }
}
