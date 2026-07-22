import 'package:agents_devui/agents_devui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'in_process_dev_host_test.dart' show buildRouter;

void main() {
  testWidgets('gallery lists agents and navigates to the chat surface',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(DevUiApp.forRouter(router: buildRouter()));
    await tester.pumpAndSettle();

    expect(find.text('Helper'), findsOneWidget);
    expect(find.text('A scripted helper.'), findsOneWidget);

    await tester.tap(find.text('Helper'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatPane), findsOneWidget);
    expect(find.byType(DebugPanel), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hi');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Hello'), findsOneWidget);
  });

  testWidgets('compact width uses bottom navigation and tabbed debug view',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(DevUiApp.forRouter(router: buildRouter()));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.tap(find.text('Helper'));
    await tester.pumpAndSettle();

    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Debug'), findsOneWidget);
  });

  testWidgets('wide width uses navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(DevUiApp.forRouter(router: buildRouter()));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
