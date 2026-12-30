import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_moments.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/cockpit_card.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_cards.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/trip_card.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../support/simulator/simulated_transport.dart';

import 'app_flow_test.dart' show NoRadioGateway, boot, settle, shutdown;
import 'live_tab_support.dart';

/// Live data – a speedometer, a trip computer – is for when the car is
/// parked, or for a passenger to watch. The dashboard says so once, the
/// first time live data is on screen, and keeps a short reminder under the
/// dials for good.
void main() {
  Finder dashboard(Finder f) =>
      find.descendant(of: find.byType(DashboardScreen), matching: f);

  Future<AppServices> connect(WidgetTester tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await openLiveData(tester);
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue);
    return s;
  }

  testWidgets('the first time live data starts, it says once to look only '
      'when parked; "Got it" puts that away for good', (tester) async {
    final s = await connect(tester);
    expect(s.settings.liveDataSafetySeen, isFalse);
    expect(dashboard(find.text(LiveDataSafetyNotice.title)), findsOneWidget);
    expect(dashboard(find.text(LiveDataSafetyNotice.body)), findsOneWidget);
    // It sits above the dials: the first thing read on the live dashboard.
    expect(
      tester.getTopLeft(dashboard(find.text(LiveDataSafetyNotice.title))).dy,
      lessThan(tester.getTopLeft(dashboard(find.byType(CockpitCard))).dy),
    );
    // The standing reminder is under the dials, inside the cockpit.
    expect(
      find.descendant(
        of: find.byType(CockpitCard),
        matching: find.text(CockpitCard.parkedNote),
      ),
      findsOneWidget,
    );

    final gotIt = dashboard(find.widgetWithText(TextButton, 'Got it'));
    expect(tester.getSize(gotIt).height, greaterThanOrEqualTo(44));
    await tester.tap(gotIt);
    await settle(tester, steps: 6);
    expect(dashboard(find.text(LiveDataSafetyNotice.title)), findsNothing);
    expect(s.settings.liveDataSafetySeen, isTrue);
    // The reminder under the dials stays.
    expect(dashboard(find.text(CockpitCard.parkedNote)), findsOneWidget);

    // Remembered on the phone.
    final reloaded = SettingsRepository(s.store);
    await reloaded.load();
    expect(reloaded.liveDataSafetySeen, isTrue);
    await shutdown(tester, s);
  });

  testWidgets('once read, a later launch shows only the reminder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = MemoryDocumentStore();
    await store.write('settings', {
      'onboardingComplete': true,
      'liveDataSafetySeen': true,
    });
    final s = await AppServices.create(store: store, gateway: NoRadioGateway());
    await s.customer.markMomentSeen(CustomerMoments.momentId);
    await tester.pumpWidget(MghApp(services: s));
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await openLiveData(tester);
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue);
    expect(dashboard(find.text(LiveDataSafetyNotice.title)), findsNothing);
    expect(dashboard(find.text(CockpitCard.parkedNote)), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('it is a quiet card, not a wall: the live data is right there '
      'and works while it shows', (tester) async {
    final s = await connect(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(dashboard(find.text(LiveDataSafetyNotice.title)), findsOneWidget);
    expect(s.live.polling, isTrue);
    await tester.tap(find.byTooltip('Pause live data'));
    await settle(tester, steps: 4);
    expect(s.live.polling, isFalse);
    await shutdown(tester, s);
  });

  testWidgets('VoiceOver hears the notice with a heading, and the button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await connect(tester);
    expect(
      tester.getSemantics(find.text(LiveDataSafetyNotice.title)),
      isSemantics(isHeader: true, label: LiveDataSafetyNotice.title),
    );
    expect(
      tester.getSemantics(find.text(LiveDataSafetyNotice.body)),
      isSemantics(label: LiveDataSafetyNotice.body),
    );
    expect(
      tester.getSemantics(find.widgetWithText(TextButton, 'Got it')),
      isSemantics(isButton: true, hasTapAction: true, label: 'Got it'),
    );
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('under Reduce Motion the card goes at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = await connect(tester);
    final cockpit = dashboard(find.byType(CockpitCard));
    await tester.tap(dashboard(find.widgetWithText(TextButton, 'Got it')));
    await tester.pump();
    await tester.pump();
    expect(dashboard(find.text(LiveDataSafetyNotice.title)), findsNothing);
    // The dials are already where they end up: nothing slides.
    final first = tester.getTopLeft(cockpit).dy;
    await settle(tester, steps: 6);
    expect(tester.getTopLeft(cockpit).dy, first);
    await shutdown(tester, s);
  });

  testWidgets('not shown before anything is connected', (tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    await openLiveData(tester);
    expect(dashboard(find.text('Connect your OBD2 scanner')), findsOneWidget);
    expect(find.text(LiveDataSafetyNotice.title), findsNothing);
    expect(find.text(CockpitCard.parkedNote), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('the trip card says it adds up by itself', (tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await openLiveData(tester);
    await settle(tester, steps: 40);
    final scrollable = find
        .descendant(
          of: find.byType(DashboardScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    await tester.scrollUntilVisible(
      dashboard(find.byType(TripCard)),
      400,
      scrollable: scrollable,
    );
    await settle(tester, steps: 4);
    expect(
      find.descendant(
        of: find.byType(TripCard),
        matching: find.textContaining(TripCard.addsUp),
      ),
      findsOneWidget,
    );
    await shutdown(tester, s);
  });

  test('whether it was read loads and saves like the other settings', () async {
    final store = MemoryDocumentStore();
    final a = SettingsRepository(store);
    await a.load();
    expect(a.liveDataSafetySeen, isFalse);
    await a.acknowledgeLiveDataSafety();
    final b = SettingsRepository(store);
    await b.load();
    expect(b.liveDataSafetySeen, isTrue);
    // Settings saved before it existed load as "not read yet".
    await store.write('settings', {'onboardingComplete': true});
    final c = SettingsRepository(store);
    await c.load();
    expect(c.liveDataSafetySeen, isFalse);
    expect(c.onboardingComplete, isTrue);
  });

  test(
    '"Got it" puts the notice away even when the phone cannot save it',
    () async {
      final store = _FlakyStore();
      final settings = SettingsRepository(store);
      await settings.load();
      var told = 0;
      settings.addListener(() => told++);
      store.failWrites = true;
      await expectLater(
        settings.acknowledgeLiveDataSafety(),
        throwsA(isA<FileSystemException>()),
      );
      // The dashboard was told, so the card has gone from the screen.
      expect(settings.liveDataSafetySeen, isTrue);
      expect(told, 1);
      // Reading it again changes nothing and saves nothing.
      await settings.acknowledgeLiveDataSafety();
      expect(told, 1);
    },
  );
}

/// A phone whose storage stops saving part-way through a session.
class _FlakyStore extends MemoryDocumentStore {
  bool failWrites = false;

  @override
  Future<void> write(String key, Object json) async {
    if (failWrites) {
      throw const FileSystemException('No space left on device');
    }
    await super.write(key, json);
  }
}
