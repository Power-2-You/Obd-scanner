import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/customer/profile_questions.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/mechanic/mechanic_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';

import '../support/simulator/simulated_transport.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;

/// Diagnose: answers from the scan, on the phone.
void main() {
  /// Words that would make the tab look unfinished to a person or to App
  /// Review.
  final placeholder = RegExp(
    r'coming soon|unavailable|not available yet|not connected yet|lorem|TODO',
    caseSensitive: false,
  );

  /// Every visible string, including text-field hints.
  List<String> visibleText(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.byType(Text)))
      t.data ?? t.textSpan?.toPlainText() ?? '',
    for (final t in tester.widgetList<RichText>(find.byType(RichText)))
      t.text.toPlainText(),
    for (final f in tester.widgetList<TextField>(find.byType(TextField)))
      f.decoration?.hintText ?? '',
  ];

  Future<AppServices> start(WidgetTester tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    return s;
  }

  Future<void> scanWith(
    WidgetTester tester,
    AppServices s,
    SimulationScenario scenario,
  ) async {
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 30);
    unawaited(s.faults.scan());
    await settle(tester, steps: 20);
  }

  Future<void> openDiagnose(WidgetTester tester) async {
    unawaited(MechanicScreen.open(tester.element(find.byType(HomeShell))));
    await settle(tester, steps: 10);
  }

  Future<void> open(WidgetTester tester, String question) async {
    await tester.ensureVisible(find.text(question));
    await tester.pump();
    await tester.tap(find.text(question));
    await settle(tester, steps: 6);
  }

  testWidgets('before a scan: the guide, a way to connect, and no all-clear', (
    tester,
  ) async {
    final s = await start(tester);
    await openDiagnose(tester);

    expect(find.text('Diagnose'), findsWidgets);
    // One next step; questions that would only say "scan first" wait.
    expect(find.text('Connect scanner'), findsOneWidget);
    expect(find.text(GuideQuestion.checkFirst.text), findsNothing);
    expect(find.text(GuideQuestion.cost.text), findsNothing);
    // The guide answers set questions; there is no free-text box.
    expect(find.byType(TextField), findsNothing);
    expect(find.text('No codes found'), findsNothing);
    expect(find.text('No warning signs found'), findsNothing);

    await open(tester, 'Is it safe to drive?');
    expect(find.text(MechanicGuide.disclaimer), findsOneWidget);
    expect(find.text('Not known yet'), findsWidgets);
    expect(
      find.textContaining('Never use your phone while driving'),
      findsOneWidget,
    );

    await shutdown(tester, s);
  });

  testWidgets('a check-engine scan: plain answers from the codes', (
    tester,
  ) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.checkEngine);
    await openDiagnose(tester);

    // The most urgent code leads, and what to check first is already open.
    expect(find.text('P0301'), findsOneWidget);
    expect(
      find.textContaining('1 of 4 codes. Check-engine light on.'),
      findsOne,
    );
    expect(find.text('In order'), findsOneWidget);
    expect(find.text('4 codes found'), findsOneWidget);
    expect(find.text('Start with P0301: Engine misfire'), findsOneWidget);
    expect(find.text('Inspect promptly'), findsNWidgets(2));
    expect(find.text('Depends on the diagnosis'), findsOneWidget);

    await open(tester, 'What do my codes mean?');
    expect(find.text('P0301'), findsNWidgets(2));
    expect(find.text('Cylinder 1 Misfire Detected'), findsNWidgets(2));
    expect(find.text('P0420'), findsOneWidget);
    expect(find.text('When P0301 was stored'), findsOneWidget);
    expect(find.text(MechanicGuide.disclaimer), findsOneWidget);

    await open(tester, 'What will it cost to fix?');
    expect(find.textContaining('can’t price a repair'), findsOneWidget);
    expect(
      visibleText(tester).where((t) => t.contains(r'$')),
      isEmpty,
      reason: 'the guide never invents prices',
    );

    await open(tester, 'Is it safe to drive?');
    expect(find.textContaining('Limit driving'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('a healthy car: no codes and no warning signs, with honest '
      'limits', (tester) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.healthyDriving);
    await openDiagnose(tester);

    expect(find.text('No codes found'), findsOneWidget);
    expect(find.text('No warning signs found'), findsOneWidget);
    expect(find.text('No repair to price'), findsOneWidget);
    await open(tester, 'Is it safe to drive?');
    expect(find.textContaining('can’t check tyres, brakes'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('nothing on Diagnose or the Account screen looks '
      'unfinished when the build has no backend', (tester) async {
    final s = await start(tester);
    await openDiagnose(tester);
    await open(tester, GuideQuestion.safety.text);
    for (final t in visibleText(tester)) {
      expect(placeholder.hasMatch(t), isFalse, reason: t);
    }

    await tester.pageBack();
    await settle(tester, steps: 8);
    final home = tester.element(find.byType(HomeShell));
    unawaited(AccountScreen.open(home));
    await settle(tester, steps: 10);
    expect(
      find.textContaining('Everything stays on this phone'),
      findsOneWidget,
    );
    for (final t in visibleText(tester)) {
      expect(placeholder.hasMatch(t), isFalse, reason: t);
    }
    await shutdown(tester, s);
  });

  testWidgets('a code’s Diagnose button starts Diagnose on that code, and '
      'nothing is called an AI', (tester) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.checkEngine);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
    await settle(tester, steps: 6);
    await tester.ensureVisible(find.text('P0420').first);
    await tester.pump();
    await tester.tap(find.text('P0420').first);
    await settle(tester, steps: 10);
    final ask = find.text('Diagnose P0420');
    expect(FaultDetailScreen.askLabel('P0420'), 'Diagnose P0420');
    await tester.ensureVisible(ask);
    await tester.pump();
    await tester.tap(ask);
    await settle(tester, steps: 10);
    expect(find.byType(MechanicScreen), findsOneWidget);
    // P0301 is more urgent, but P0420 is what was asked about.
    expect(find.text('P0420'), findsOneWidget);
    expect(find.text('P0301'), findsNothing);
    expect(s.mechanic.pendingCode, isNull, reason: 'the code was used up');
    expect(find.textContaining(RegExp(r'\bAI\b')), findsNothing);
    // The profile question offers the guide; the stored answer is the same.
    expect(
      ProfileQuestions.byId('app_wants')!.hasOption('ask_mechanic'),
      isTrue,
    );
    await shutdown(tester, s);
  });

  testWidgets('a code opened from Diagnose goes back to the same Diagnose', (
    tester,
  ) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.checkEngine);
    await openDiagnose(tester);
    await open(tester, GuideQuestion.codes.text);
    await tester.ensureVisible(find.text('P0420'));
    await tester.pump();
    await tester.tap(find.text('P0420'));
    await settle(tester, steps: 10);
    await tester.ensureVisible(find.text('Diagnose P0420'));
    await tester.pump();
    await tester.tap(find.text('Diagnose P0420'));
    await settle(tester, steps: 10);
    expect(find.byType(FaultDetailScreen), findsNothing);
    expect(find.byType(MechanicScreen, skipOffstage: false), findsOneWidget);
    // Now the lead, and listed first.
    expect(find.text('P0420'), findsNWidgets(2));
    await shutdown(tester, s);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('every open answer fits at ${(scale * 100).round()}% text on '
        'a 320-point phone', (tester) async {
      final s = await start(tester);
      await scanWith(tester, s, SimulationScenario.checkEngine);
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDiagnose(tester);
      for (final q in GuideQuestion.values) {
        await open(tester, q.text);
        expect(tester.takeException(), isNull, reason: q.text);
      }
      await shutdown(tester, s);
    });
  }
}
