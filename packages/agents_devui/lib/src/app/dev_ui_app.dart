/// App entry: theme, go_router wiring, and the adaptive shell.
library;

import 'package:agents_router/agents_router.dart';
import 'package:extensions/logging.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../host/dev_host.dart';
import '../host/in_process_dev_host.dart';
import '../screens/agent_screen.dart';
import '../screens/gallery_screen.dart';
import '../screens/insights_screen.dart';
import '../state/dev_ui_controller.dart';
import 'adaptive.dart';
import 'dev_ui_theme.dart';

/// Launches the dev UI as the running app — the in-process equivalent of
/// Microsoft DevUI's `serve(entities: [...], auto_open: true)`.
///
/// ```dart
/// final router = AgentsRouter()
///   ..registerBackend(LlamaBackend(orchestrator))
///   ..registerAgent(RoutedAgentSpec(id: 'helper', instructions: '…'));
/// runDevUi(router: router);
/// ```
void runDevUi({
  required AgentsRouter router,
  Color? seedColor,
  LoggerFactory? loggerFactory,
}) {
  runApp(DevUiApp.forRouter(
    router: router,
    seedColor: seedColor,
    loggerFactory: loggerFactory,
  ));
}

class DevUiApp extends StatefulWidget {
  const DevUiApp({super.key, required this.host, this.seedColor});

  /// Convenience for the common case: bind an [AgentsRouter] in-process.
  DevUiApp.forRouter({
    super.key,
    required AgentsRouter router,
    this.seedColor,
    LoggerFactory? loggerFactory,
  }) : host = InProcessDevHost(router, loggerFactory: loggerFactory);

  final DevHost host;
  final Color? seedColor;

  @override
  State<DevUiApp> createState() => _DevUiAppState();
}

class _DevUiAppState extends State<DevUiApp> {
  late final DevUiController _controller = DevUiController(widget.host);
  late final GoRouter _router = _buildRouter();

  static const _destinations = [
    ShellDestination(
      route: '/',
      icon: Icons.grid_view_outlined,
      selectedIcon: Icons.grid_view_rounded,
      label: 'Agents',
    ),
    ShellDestination(
      route: '/insights',
      icon: Icons.insights_outlined,
      selectedIcon: Icons.insights,
      label: 'Insights',
    ),
  ];

  GoRouter _buildRouter() {
    return GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) {
            final location = state.uri.path;
            final selected = location.startsWith('/insights') ? 1 : 0;
            return AdaptiveShell(
              destinations: _destinations,
              selectedIndex: selected,
              onSelect: (index) =>
                  context.go(_destinations[index].route),
              child: child,
            );
          },
          routes: [
            GoRoute(
              path: '/',
              pageBuilder: (context, state) => _fadeThrough(
                state,
                GalleryScreen(controller: _controller),
              ),
            ),
            GoRoute(
              path: '/insights',
              pageBuilder: (context, state) => _fadeThrough(
                state,
                InsightsScreen(controller: _controller),
              ),
            ),
            GoRoute(
              path: '/agents/:id',
              pageBuilder: (context, state) => _fadeThrough(
                state,
                AgentScreen(
                  controller: _controller,
                  entityId: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Fade-through page transition (Material motion), hand-rolled to stay
  /// dependency-free.
  CustomTransitionPage<void> _fadeThrough(
    GoRouterState state,
    Widget child,
  ) {
    return CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 260),
      transitionsBuilder: (context, animation, secondary, child) {
        final fade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.35, 1, curve: Curves.easeOut),
        );
        final scale = Tween<double>(begin: 0.97, end: 1).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: fade,
          child: ScaleTransition(scale: scale, child: child),
        );
      },
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    widget.host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Agents DevUI',
      debugShowCheckedModeBanner: false,
      theme: devUiTheme(Brightness.light, seedColor: widget.seedColor),
      darkTheme: devUiTheme(Brightness.dark, seedColor: widget.seedColor),
      routerConfig: _router,
    );
  }
}
