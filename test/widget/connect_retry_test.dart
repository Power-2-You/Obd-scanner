import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';

import 'app_flow_test.dart' show NoRadioGateway, settle;

/// A radio that finds one scanner when asked and never manages to connect,
/// counting each attempt by device.
class _FailingRadio extends NoRadioGateway {
  final _hits = StreamController<BleScanHit>.broadcast();
  final attempts = <String>[];

  void announce() => _hits.add(
    const BleScanHit(
      deviceId: 'NEW-SCANNER',
      name: 'OBDII',
      rssi: -58,
      serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
      manufacturerIds: [],
    ),
  );

  @override
  Future<BleAvailability> availability() async => BleAvailability.poweredOn;

  @override
  Stream<BleScanHit> get scanResults => _hits.stream;

  @override
  Future<void> connect(
    String deviceId, {
    Duration timeout = Duration.zero,
  }) async {
    attempts.add(deviceId);
    throw const TransportException(
      TransportFailure.timeout,
      'The scanner did not answer. Make sure it is plugged in and the '
      'ignition is on.',
    );
  }
}

void main() {
  testWidgets('a failed connection offers to try the same scanner again – '
      'not the one remembered – with the tips open', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final radio = _FailingRadio();
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: radio,
      aiService: const UnconfiguredAiMechanicService(),
    );
    await s.settings.completeOnboarding();
    // An IQ that connected before, and is not the one about to fail.
    await s.settings.rememberDevice(
      const SavedDevice(
        kind: TransportKind.bleElm327,
        id: 'REMEMBERED-IQ',
        name: 'IQ',
      ),
    );
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);

    await tester.tap(find.text('Search for scanners'));
    await tester.pump(const Duration(milliseconds: 600));
    radio.announce();
    await settle(tester, steps: 6);
    await tester.tap(find.text('OBDII').first);
    // Stopping the search finishes on the real event loop.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settle(tester, steps: 20);
    expect(s.connection.phase, ConnectionPhase.failed);
    expect(radio.attempts, ['NEW-SCANNER']);

    // The tips the words point to are open.
    expect(find.textContaining('Check the tips below'), findsOneWidget);
    final tips = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
    expect(tips.initiallyExpanded, isTrue);

    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settle(tester, steps: 20);
    expect(radio.attempts, ['NEW-SCANNER', 'NEW-SCANNER']);
    expect(find.text('Choose another scanner'), findsOneWidget);

    unawaited(s.connection.disconnect());
    await settle(tester, steps: 10);
  });
}
