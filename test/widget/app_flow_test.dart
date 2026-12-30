import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_moments.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/gauges.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';

import '../support/simulator/simulated_transport.dart';

class NoRadioGateway implements BleGateway {
  @override
  Future<BleAvailability> availability() async => BleAvailability.unsupported;
  @override
  Stream<BleAvailability> get availabilityChanges => const Stream.empty();
  @override
  Future<void> requestPermissions() async {}
  @override
  Stream<BleScanHit> get scanResults => const Stream.empty();
  @override
  Future<void> startScan({List<String> withServices = const []}) async {}
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(
    String deviceId, {
    Duration timeout = Duration.zero,
  }) async => throw UnsupportedError('no radio');
  @override
  Future<void> disconnect(String deviceId) async {}
  @override
  Stream<bool> connectionChanges(String deviceId) => const Stream.empty();
  @override
  Future<List<GattServiceInfo>> discoverServices(String deviceId) async =>
      const [];
  @override
  Future<void> subscribe(
    String d,
    String s,
    String c, {
    bool indicate = false,
  }) async {}
  @override
  Stream<Uint8List> values(String d, String c) => const Stream.empty();
  @override
  Future<void> write(
    String d,
    String s,
    String c,
    Uint8List v, {
    bool withoutResponse = false,
  }) async {}
}

Future<AppServices> boot(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532); // iPhone-sized
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final services = await AppServices.create(
    store: MemoryDocumentStore(),
    gateway: NoRadioGateway(),
  );
  // The one-time warranty sheet has its own tests; here it would cover the
  // screen being checked.
  await services.customer.markMomentSeen(CustomerMoments.momentId);
  await tester.pumpWidget(MghApp(services: services));
  await tester.pump();
  return services;
}

Future<void> settle(WidgetTester tester, {int steps = 20, int ms = 150}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

Future<void> shutdown(WidgetTester tester, AppServices s) async {
  s.live.stop();
  await tester.runAsync(s.connection.disconnect);
  await settle(tester, steps: 10);
}

void main() {
  testWidgets('onboarding → connect → live RPM on the Live data tab', (
    tester,
  ) async {
    final s = await boot(tester);
    expect(find.text('Read, diagnose and clear fault codes'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await settle(tester, steps: 5);
    expect(find.text('Allow Bluetooth'), findsOneWidget);
    await tester.tap(find.text('Connect scanner'));
    await settle(tester, steps: 8);

    // Connect screen opened from onboarding.
    expect(find.text('Connect your OBD2 scanner'), findsOneWidget);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 30);

    expect(
      s.connection.isReady,
      isTrue,
      reason: s.connection.error?.toString(),
    );
    expect(find.text('Your scanner is connected'), findsOneWidget);

    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await settle(tester, steps: 10);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.live]).last);
    await settle(tester, steps: 30);

    // Live data: the RPM gauge. ("Engine" is also a
    // filter chip and a section further down, so look for the dial itself.)
    expect(
      find.byWidgetPredicate((w) => w is ArcGauge && w.label == 'Engine'),
      findsOneWidget,
    );
    expect(s.live.polling, isTrue);
    expect(s.live.readings[Pids.rpm]?.hasValue, isTrue);
    // Remembered, so the next connection is one tap.
    expect(s.settings.savedDevice, isNotNull);

    await shutdown(tester, s);
  });

  testWidgets(
    'fault scan shows codes, a way to clear them, and the detail screen',
    (tester) async {
      final s = await boot(tester);
      await s.settings.completeOnboarding();
      await settle(tester, steps: 4);

      unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
      await settle(tester, steps: 30);
      expect(s.connection.isReady, isTrue);

      await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
      await settle(tester, steps: 4);
      // On screen, as a person would scroll it.
      await tester.ensureVisible(find.text('Scan for codes'));
      await settle(tester, steps: 2);
      await tester.tap(find.text('Scan for codes'));
      await settle(tester, steps: 30);

      expect(find.text('P0301'), findsOneWidget);
      expect(find.text('Cylinder 1 Misfire Detected'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Pending codes'),
        200,
      );
      expect(find.textContaining('Pending codes'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('P0301'), -200);
      // Clearing is offered on the Scan tab, and never done by itself.
      await tester.tap(find.text(HomeTabs.labels[HomeTabs.scan]).last);
      await settle(tester, steps: 6);
      expect(find.text('Clear codes'), findsOneWidget);
      expect(s.faults.clearing, isFalse);
      await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
      await settle(tester, steps: 6);

      await tester.tap(find.text('P0301'));
      await settle(tester, steps: 10);
      expect(find.text('Confirmed from your vehicle'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Further diagnosis required'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Further diagnosis required'), findsOneWidget);

      await shutdown(tester, s);
    },
  );
}
