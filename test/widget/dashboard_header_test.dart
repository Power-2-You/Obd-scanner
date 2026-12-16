import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/brand.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;

/// The logo on the dashboard is only the logo in an App Store build: no
/// hidden long-press into diagnostics (App Review guideline 2.3.1). Builds
/// made for the team keep the shortcut.
void main() {
  /// The app, with a dashboard built for [developerTools] on top of it.
  Future<AppServices> show(
    WidgetTester tester, {
    required bool developerTools,
  }) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    Navigator.of(tester.element(find.byType(HomeShell))).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            Scaffold(body: DashboardScreen(developerTools: developerTools)),
      ),
    );
    await settle(tester, steps: 8);
    return s;
  }

  Finder logo() => find.descendant(
    of: find.byType(DashboardScreen),
    matching: find.byType(BrandWordmark),
  );

  SemanticsNode logoSemantics(WidgetTester tester) =>
      tester.getSemantics(find.bySemanticsLabel('My Garage Hero IQ'));

  testWidgets('without the developer tools the logo has no hidden gesture', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await show(tester, developerTools: false);
    expect(logo(), findsOneWidget);

    await tester.longPress(logo());
    await settle(tester, steps: 8);
    expect(find.byType(DeveloperScreen), findsNothing);
    expect(find.text(DeveloperScreen.title), findsNothing);

    // VoiceOver hears the name only: no long-press action, no hint.
    final node = logoSemantics(tester);
    final data = node.getSemanticsData();
    expect(data.label, 'My Garage Hero IQ');
    expect(data.hasAction(SemanticsAction.longPress), isFalse);
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    expect(node.hintOverrides, isNull);
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('with the developer tools a long-press opens the scanner '
      'diagnostics', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await show(tester, developerTools: true);
    final node = logoSemantics(tester);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    expect(node.hintOverrides?.onLongPressHint, 'Open scanner diagnostics');

    await tester.longPress(logo());
    await settle(tester, steps: 8);
    expect(find.byType(DeveloperScreen), findsOneWidget);
    expect(find.text(DeveloperScreen.title), findsOneWidget);
    await shutdown(tester, s);
    handle.dispose();
  });
}
