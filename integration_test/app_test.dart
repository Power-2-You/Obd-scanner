// On-device end-to-end test (iPhone, iOS Simulator or Android).
//
//   flutter test integration_test/app_test.dart -d <device-id>
//
// Uses the test suite's simulated scanner, so no hardware is needed.

import 'dart:async';

import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../test/support/simulator/simulated_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('connect, live data, read codes, open Clear codes', (
    tester,
  ) async {
    final s = await AppServices.create(store: MemoryDocumentStore());
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 300),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    Future<void> tab(int i) async {
      await tester.tap(find.text(HomeTabs.labels[i]).hitTestable().last);
      await tester.pump(const Duration(milliseconds: 500));
    }

    // Opens on Scan, with one next step.
    expect(find.text('Connect scanner').hitTestable(), findsOneWidget);

    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    for (var i = 0; i < 60 && !s.connection.isReady; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(s.connection.isReady, isTrue);

    // A first connection may offer to save the scanner's details: decline.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    final notNow = find.text('Not now').hitTestable();
    if (notNow.evaluate().isNotEmpty) {
      await tester.tap(notNow.last);
      await tester.pump(const Duration(seconds: 1));
    }

    await tab(HomeTabs.live);
    for (
      var i = 0;
      i < 40 && s.live.readings[Pids.rpm]?.hasValue != true;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(s.live.readings[Pids.rpm]?.hasValue, isTrue);

    s.live.stop();
    await tab(HomeTabs.scan);
    await tester.tap(find.text('Scan for codes').hitTestable());
    await tester.pump();
    for (var i = 0; i < 40 && s.faults.scanning; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(milliseconds: 500));
    await tab(HomeTabs.codes);
    expect(find.text('P0301'), findsWidgets);

    // Clearing asks first: opening the screen sends nothing.
    await tab(HomeTabs.scan);
    final clear = find.text('Clear codes').hitTestable();
    await tester.scrollUntilVisible(
      clear,
      120,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.tap(clear);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Fix the fault first'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Clear \d+ codes?$')), findsOneWidget);
    expect(s.faults.allCodes, isNotEmpty);

    unawaited(s.connection.disconnect());
    await tester.pump(const Duration(seconds: 1));
  });
}
