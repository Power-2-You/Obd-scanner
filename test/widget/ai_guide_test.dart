import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_controller.dart';
import 'package:my_garage_hero_iq/ai/mechanic_guide.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/config/app_config.dart';
import 'package:my_garage_hero_iq/customer/profile_questions.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/ai/ai_mechanic_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/floating_nav.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:provider/provider.dart';

import 'app_flow_test.dart' show FakeAi, boot, settle, shutdown;

/// The AI Mechanic tab when the build has no AI proxy (the likely first App
/// Store build): a built-in guide that answers from the scan, on the phone.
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

  Future<AppServices> start(WidgetTester tester, {bool ai = false}) async {
    final s = await boot(tester, ai: ai ? FakeAi() : null);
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

  Future<void> openTab(WidgetTester tester) async {
    await tester.tap(find.text(HomeTabs.mechanicLabel).last);
    await settle(tester, steps: 6);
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
    await openTab(tester);

    expect(find.text('Mechanic guide'), findsOneWidget);
    expect(find.text('Get answers about your car'), findsOneWidget);
    expect(find.text('Connect My IQ'), findsOneWidget);
    expect(find.text('Try the demo IQ'), findsOneWidget);
    for (final q in GuideQuestion.values) {
      await tester.ensureVisible(find.text(q.text));
      expect(find.text(q.text), findsOneWidget, reason: q.text);
    }
    // No free-text box without an AI to answer it.
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Codes not read yet'), findsWidgets);
    expect(find.text('No fault codes'), findsNothing);
    expect(find.text('No warning signs found'), findsNothing);

    await open(tester, 'Is it safe to keep driving?');
    expect(find.text(MechanicGuide.label), findsOneWidget);
    expect(find.text('Not known yet'), findsWidgets);
    expect(
      find.textContaining('Never use your phone while driving'),
      findsOneWidget,
    );

    // The demo is one tap away, for anyone without a scanner.
    await tester.ensureVisible(find.text('Try the demo IQ').first);
    await tester.pump();
    await tester.tap(find.text('Try the demo IQ').first);
    await settle(tester, steps: 10);
    expect(find.text('Demo scenarios'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('a check-engine scan: plain answers from the codes, labelled '
      'simulated', (tester) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.checkEngine);
    await openTab(tester);

    expect(find.textContaining('Simulated data'), findsWidgets);
    expect(find.text('Your scan'), findsOneWidget);
    expect(find.text('Check-engine light'), findsOneWidget);
    expect(find.text('4 codes found'), findsOneWidget);
    expect(find.text('Start with P0301: Engine misfire'), findsOneWidget);
    expect(find.text('Inspect promptly'), findsOneWidget);
    expect(find.text('Depends on the diagnosis'), findsOneWidget);

    await open(tester, 'What do my codes mean?');
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text('Cylinder 1 Misfire Detected'), findsOneWidget);
    expect(find.text('P0420'), findsOneWidget);
    expect(find.text('When P0301 was stored'), findsOneWidget);
    expect(find.text(MechanicGuide.label), findsOneWidget);
    expect(find.textContaining('Simulated data'), findsWidgets);

    await open(tester, 'Could this be expensive?');
    expect(find.textContaining('can’t price a repair'), findsOneWidget);
    expect(
      visibleText(tester).where((t) => t.contains(r'$')),
      isEmpty,
      reason: 'the guide never invents prices',
    );

    await open(tester, 'Is it safe to keep driving?');
    expect(find.textContaining('Limit driving'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('a healthy car: no codes and no warning signs, with honest '
      'limits', (tester) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.healthyDriving);
    await openTab(tester);

    expect(find.text('No fault codes'), findsOneWidget);
    expect(find.text('No warning signs found'), findsOneWidget);
    expect(find.text('No repair to price'), findsOneWidget);
    await open(tester, 'Is it safe to keep driving?');
    expect(find.textContaining('can’t check tyres, brakes'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('nothing in the AI tab or the Account screen looks unfinished '
      'when the build has no AI and no backend', (tester) async {
    final s = await start(tester);
    await openTab(tester);
    // Open every answer so all of its words are on screen.
    for (final q in GuideQuestion.values) {
      await open(tester, q.text);
    }
    for (final t in visibleText(tester)) {
      expect(placeholder.hasMatch(t), isFalse, reason: t);
    }

    final home = tester.element(find.byType(HomeShell));
    unawaited(AccountScreen.open(home));
    await settle(tester, steps: 10);
    expect(find.text('Your data stays on this phone'), findsOneWidget);
    for (final t in visibleText(tester)) {
      expect(placeholder.hasMatch(t), isFalse, reason: t);
    }
    await shutdown(tester, s);
  });

  testWidgets('without the AI proxy nothing is called an AI: the tab, the '
      'fault page button and the profile question', (tester) async {
    final s = await start(tester);
    // The tab is the built-in guide's, with a book rather than a sparkle.
    expect(HomeTabs.mechanicLabel, 'Mechanic');
    Finder inBar(Finder f) =>
        find.descendant(of: find.byType(FloatingNavBar), matching: f);
    expect(inBar(find.text('Mechanic')), findsOneWidget);
    expect(inBar(find.byIcon(Icons.menu_book_outlined)), findsOneWidget);
    expect(inBar(find.byIcon(Icons.auto_awesome_outlined)), findsNothing);
    expect(find.text('AI Mechanic'), findsNothing);
    // The profile question offers the guide; the stored answer is the same.
    final wants = ProfileQuestions.byId('app_wants')!;
    expect(wants.hasOption('ask_mechanic'), isTrue);
    expect(wants.labelFor('ask_mechanic'), 'Ask the mechanic guide');

    // A fault page's button names the guide, and still takes its code there.
    await scanWith(tester, s, SimulationScenario.checkEngine);
    await tester.tap(find.text('Faults').last);
    await settle(tester, steps: 6);
    await tester.ensureVisible(find.text('P0301').first);
    await tester.pump();
    await tester.tap(find.text('P0301').first);
    await settle(tester, steps: 10);
    final ask = find.text('Ask the mechanic guide about P0301');
    expect(
      FaultDetailScreen.askLabel('P0301'),
      'Ask the mechanic guide about P0301',
    );
    await tester.ensureVisible(ask);
    await tester.pump();
    await tester.tap(ask);
    await settle(tester, steps: 10);
    expect(find.text('Mechanic guide'), findsOneWidget);
    expect(find.text(MechanicGuide.label), findsWidgets);
    expect(s.ai.draft, isNull, reason: 'the guide used the question');
    await shutdown(tester, s);
  }, skip: AppConfig.aiConfigured);

  testWidgets('a question from a fault page opens the guide on that code', (
    tester,
  ) async {
    final s = await start(tester);
    await scanWith(tester, s, SimulationScenario.checkEngine);
    s.ai.draft =
        'What does P0420 mean for my car, and what should I check first?';
    await openTab(tester);
    await settle(tester, steps: 6);

    // Both answers are open, and the code asked about is explained first.
    expect(find.text(MechanicGuide.label), findsNWidgets(2));
    final p0420 = tester.getTopLeft(find.text('P0420'));
    final p0301 = tester.getTopLeft(find.text('P0301'));
    expect(p0420.dy, lessThan(p0301.dy));
    expect(s.ai.draft, isNull, reason: 'the draft was used up');
    await shutdown(tester, s);
  });

  testWidgets('with the AI configured, the guide is one tap away and the AI '
      'flow is unchanged', (tester) async {
    final s = await start(tester, ai: true);
    await openTab(tester);
    expect(find.text('AI Mechanic'), findsWidgets);
    expect(find.text('Built-in guide'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Try asking'), findsOneWidget);

    await tester.tap(find.text('Built-in guide'));
    await settle(tester, steps: 6);
    expect(find.byType(TextField), findsNothing);
    await open(tester, 'Is it safe to keep driving?');
    expect(find.text(MechanicGuide.label), findsOneWidget);
    expect(find.text('Before you ask'), findsNothing, reason: 'nothing sent');

    await tester.ensureVisible(find.text('AI mechanic'));
    await tester.pump();
    await tester.tap(find.text('AI mechanic'));
    await settle(tester, steps: 6);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('Is it safe to keep driving?'));
    await settle(tester, steps: 6);
    expect(find.text('Before you ask'), findsOneWidget);
    await shutdown(tester, s);
  });

  group('room for a floating tab bar', () {
    Future<void> pumpTab(WidgetTester tester, AppServices s) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider.value(value: s),
            ChangeNotifierProvider.value(value: s.settings),
            ChangeNotifierProvider.value(value: s.vehicles),
            ChangeNotifierProvider.value(value: s.connection),
            ChangeNotifierProvider.value(value: s.live),
            ChangeNotifierProvider.value(value: s.faults),
            ChangeNotifierProvider<AiMechanicController>.value(value: s.ai),
          ],
          child: MaterialApp(
            home: Builder(
              // What a Scaffold with extendBody gives its body.
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(padding: const EdgeInsets.only(bottom: 100)),
                child: const Scaffold(body: AiMechanicScreen()),
              ),
            ),
          ),
        ),
      );
      await settle(tester, steps: 4);
    }

    testWidgets('the guide pads its scroll content by the bar', (tester) async {
      final s = await start(tester);
      await pumpTab(tester, s);
      final scroll = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView).first,
      );
      expect(scroll.padding!.resolve(TextDirection.ltr).bottom, 24 + 100);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });

    testWidgets('the question box sits above the bar', (tester) async {
      final s = await start(tester, ai: true);
      await pumpTab(tester, s);
      final box = tester.getRect(find.byType(TextField));
      final screen = tester.getSize(find.byType(Scaffold));
      expect(box.bottom, lessThanOrEqualTo(screen.height - 100));
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });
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
      await openTab(tester);
      for (final q in GuideQuestion.values) {
        await open(tester, q.text);
        expect(tester.takeException(), isNull, reason: q.text);
      }
      await shutdown(tester, s);
    });
  }
}
