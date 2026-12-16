import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import 'app_flow_test.dart' show boot, settle, shutdown;

/// In an App Store build the scanner diagnostics are a support tool: how the
/// connection stands and a log the person can choose to share. The team's
/// tools – the milestone test, raw traffic, hardware inspection – and their
/// internal wording ("not verified", "NOT passed") are only in builds made
/// for the team.
void main() {
  setUpAll(loadScreenshotFonts);

  Future<AppServices> open(
    WidgetTester tester, {
    required bool developerTools,
  }) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 30);
    expect(s.connection.isReady, isTrue);
    Navigator.of(tester.element(find.byType(HomeShell))).push(
      MaterialPageRoute<void>(
        builder: (_) => DeveloperScreen(developerTools: developerTools),
      ),
    );
    await settle(tester, steps: 10);
    return s;
  }

  List<String> tabNames(WidgetTester tester) => [
    for (final t in tester.widgetList<Tab>(find.byType(Tab))) t.text!,
  ];

  /// Every piece of text on the screen now.
  Iterable<String> words(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.byType(Text)))
      t.data ?? t.textSpan?.toPlainText() ?? '',
  ];

  /// Scrolls the open tab from top to bottom, collecting its text.
  Future<Set<String>> readTab(WidgetTester tester) async {
    final seen = <String>{...words(tester)};
    final lists = find.descendant(
      of: find.byType(TabBarView),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    for (final state in tester.stateList<ScrollableState>(lists)) {
      final p = state.position;
      while (true) {
        seen.addAll(words(tester));
        if (p.pixels >= p.maxScrollExtent) break;
        p.jumpTo((p.pixels + 300).clamp(0, p.maxScrollExtent));
        await tester.pump();
      }
    }
    return seen;
  }

  Future<void> openTab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(Tab, name));
    await settle(tester, steps: 6);
  }

  const internal = [
    'verified',
    'NOT passed',
    'Milestone',
    'milestone',
    'IQ adapter',
    'Hardware',
    'hardware',
    'Inspect',
    'Scan all nearby',
    'SwiftOBD2',
    'Profile source',
    'Developer',
  ];

  testWidgets('an App Store build: connection status and a log to share, '
      'none of the team\'s tools or wording', (tester) async {
    final s = await open(tester, developerTools: false);
    expect(find.text('Scanner diagnostics'), findsOneWidget);
    expect(tabNames(tester), ['Status', 'Log']);

    final status = await readTab(tester);
    expect(status, contains('Connection'));
    expect(status, contains('State'));
    await openTab(tester, 'Log');
    final log = await readTab(tester);
    expect(
      log.any((t) => t.contains('Personal details are taken out')),
      isTrue,
    );
    expect(find.widgetWithText(TextButton, 'Share'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Clear'), findsOneWidget);

    for (final text in {...status, ...log}) {
      for (final word in internal) {
        expect(text, isNot(contains(word)), reason: 'shown: "$text"');
      }
    }
    await shutdown(tester, s);
  });

  testWidgets('a build for the team keeps every tool', (tester) async {
    final s = await open(tester, developerTools: true);
    expect(tabNames(tester), [
      'Status',
      'Milestone',
      'Traffic',
      'Log',
      'Hardware',
    ]);
    await openTab(tester, 'Hardware');
    expect(find.text('IQ adapter not verified'), findsOneWidget);
    expect(find.text('Share hardware report'), findsOneWidget);
    await openTab(tester, 'Milestone');
    expect(find.text('Run milestone test'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('the support view fits at 200% text on a 320-point phone', (
    tester,
  ) async {
    final s = await open(tester, developerTools: false);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester, steps: 6);
    expect(tester.takeException(), isNull);
    await readTab(tester);
    expect(tester.takeException(), isNull);
    await openTab(tester, 'Log');
    await readTab(tester);
    expect(tester.takeException(), isNull);
    // Both log actions are still 44-pt targets.
    for (final label in ['Clear', 'Share']) {
      final button = find.widgetWithText(TextButton, label);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    }
    await shutdown(tester, s);
  });
}
