import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';

import '../support/simulator/simulated_elm327.dart';
import '../support/simulator/simulated_transport.dart';

import '../transport/connection_harness.dart' show ConnectionHarness;
import '../transport/fake_ble.dart';
import 'app_flow_test.dart' show settle;

/// Once a scanner is connected, the screen offers the first scan – and, with
/// a real car that may be about to drive off, says the app is for when it's
/// parked.
void main() {
  Future<AppServices> start(WidgetTester tester, BleGateway gateway) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: gateway,
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s));
    await settle(tester, steps: 6);
    return s;
  }

  Future<void> openConnect(WidgetTester tester) async {
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
  }

  testWidgets('a real scanner: use it parked, and go straight to a scan', (
    tester,
  ) async {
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
    await openConnect(tester);
    expect(find.text('Your scanner is connected'), findsOneWidget);
    expect(find.textContaining('Use the app while parked'), findsOneWidget);

    // The next step is the scan: it closes this screen and starts reading.
    expect(find.text('Done'), findsOneWidget);
    await tester.tap(find.text('Scan for codes'));
    for (var i = 0; i < 100 && !s.faults.hasResult; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(s.faults.hasResult, isTrue);
    await settle(tester, steps: 6);
    expect(find.text('Connect your OBD2 scanner'), findsNothing);
    s.live.stop();
    await tester.runAsync(s.connection.disconnect);
    await settle(tester, steps: 10);
  });
}
