import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../transport/connection_harness.dart' show ConnectionHarness;
import '../transport/fake_ble.dart';
import 'app_flow_test.dart' show NoRadioGateway, settle;

/// Once a scanner is connected, the screen points to the dashboard – and,
/// with a real car that may be about to drive off, says live data is for
/// when it's parked.
void main() {
  Future<AppServices> start(WidgetTester tester, BleGateway gateway) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: gateway,
      aiService: const UnconfiguredAiMechanicService(),
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await settle(tester, steps: 6);
    return s;
  }

  Future<void> openConnect(WidgetTester tester) async {
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
  }

  testWidgets('a real scanner: see live data only when parked', (tester) async {
    final radio = FakeBleGateway(
      services: elmProfileServices(),
      elm: SimulatedElm327(
        vehicle: SimulatedVehicle.forScenario(
          SimulationScenario.healthyDriving,
          clock: () => DateTime(2026),
        ),
      ),
    );
    final s = await start(tester, radio);
    final saved = ConnectionHarness().saved;
    unawaited(s.connection.connectSavedBle(saved));
    for (var i = 0; i < 60 && !s.connection.isReady; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(s.connection.isReady, isTrue);
    expect(s.connection.isSimulated, isFalse);
    await openConnect(tester);
    expect(find.text('Your scanner is connected'), findsOneWidget);
    expect(
      find.text(
        'Head to the dashboard to see live data – check it only when '
        'parked, or let a passenger hold the phone.',
      ),
      findsOneWidget,
    );
    s.live.stop();
    await tester.runAsync(s.connection.disconnect);
    await settle(tester, steps: 10);
  });

  testWidgets('the demo scanner: just the way to the dashboard', (
    tester,
  ) async {
    final s = await start(tester, NoRadioGateway());
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    await openConnect(tester);
    expect(find.text('Demo scanner connected'), findsOneWidget);
    expect(
      find.text('Head to the dashboard to see live data.'),
      findsOneWidget,
    );
    s.live.stop();
    await tester.runAsync(s.connection.disconnect);
    await settle(tester, steps: 10);
  });
}
