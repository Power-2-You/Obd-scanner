import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_elm_transport.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_profiles.dart';
import 'package:my_garage_hero_iq/transport/iq/iq_adapter.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'fake_ble.dart';

void main() {
  final genericAccess = svc('1800', {
    '2A00': ['read'],
  });

  test('documented FFF0 profile: full session over BLE chunks', () async {
    final gw = FakeBleGateway(
      services: [
        genericAccess,
        svc('FFF0', {
          'FFF1': ['read', 'notify'],
          'FFF2': ['write', 'writeWithoutResponse'],
        }),
      ],
      elm: SimulatedElm327(
        vehicle: SimulatedVehicle.forScenario(
          SimulationScenario.healthyDriving,
          clock: () => DateTime(2026),
        ),
      ),
    );
    final log = DiagnosticLog();
    final t = BleElmTransport(
      gateway: gw,
      deviceId: 'AA:BB:CC:DD:EE:FF',
      deviceName: 'OBDII',
      log: log,
    );
    await t.open();
    expect(t.carriesElmSerial, isTrue);
    expect(t.details.profileName, contains('FFF0'));
    expect(gw.subscriptions, [bleUuid('FFF1')]);

    final s = Elm327Session(
      channel: ElmChannel(transport: t, log: log),
      log: log,
    );
    await s.identify();
    await s.initialise();
    await s.discoverSupportedPids();
    final rpm = await s.readPid(Pids.rpm);
    expect(rpm.value, 820);
    // Every write went to the documented write characteristic.
    expect(gw.writes.every((w) => w.$2 == bleUuid('FFF2')), isTrue);
    // Device MAC is masked in logs.
    expect(
      log.entries.any((e) => e.message.contains('AA:BB:CC:DD:EE:FF')),
      isFalse,
    );
  });

  test('FFE0 single-characteristic profile is matched', () {
    final m = BleProfiles.match([
      svc('FFE0', {
        'FFE1': ['read', 'write', 'notify'],
      }),
    ]);
    expect(m.matched, isTrue);
    expect(m.profile!.id, 'ffe0');
  });

  test('profile service present but wrong properties → no match', () {
    final m = BleProfiles.match([
      svc('FFF0', {
        'FFF1': ['read'],
        'FFF2': ['read'],
      }),
    ]);
    expect(m.matched, isFalse);
  });

  test('unknown GATT layout: inspected read-only, never written', () async {
    final gw = FakeBleGateway(
      services: [
        genericAccess,
        svc('6E400001-B5A3-F393-E0A9-E50E24DCCA9E', {
          '6E400002-B5A3-F393-E0A9-E50E24DCCA9E': ['write'],
          '6E400003-B5A3-F393-E0A9-E50E24DCCA9E': ['notify'],
        }),
      ],
    );
    final t = BleElmTransport(
      gateway: gw,
      deviceId: 'dev',
      deviceName: 'Mystery',
      log: DiagnosticLog(),
    );
    await expectLater(
      t.open(),
      throwsA(
        isA<TransportException>().having(
          (e) => e.failure,
          'failure',
          TransportFailure.unsupportedProfile,
        ),
      ),
    );
    expect(gw.writes, isEmpty);
    expect(gw.subscriptions, isEmpty);
    expect(gw.connected, isFalse);
    expect(t.details.gattServices, hasLength(2)); // kept for the dev screen
    await expectLater(
      t.write(Uint8List.fromList([0x41])),
      throwsA(isA<TransportException>()),
    );
    expect(gw.writes, isEmpty);
  });

  test('inspectOnly never writes', () async {
    final gw = FakeBleGateway(
      services: [
        svc('FFF0', {
          'FFF1': ['notify'],
          'FFF2': ['write'],
        }),
      ],
    );
    final t = BleElmTransport(
      gateway: gw,
      deviceId: 'dev',
      deviceName: 'X',
      log: DiagnosticLog(),
    );
    final services = await t.inspectOnly();
    expect(services, hasLength(1));
    expect(gw.writes, isEmpty);
    expect(t.state, LinkState.disconnected);
  });

  test('IQ adapter is unverified and refuses to be used', () {
    expect(IqAdapterSpec.verified, isFalse);
    expect(
      IqAdapterSpec.isIq(
        const BleScanHit(
          deviceId: 'x',
          name: 'IQ-1234',
          rssi: -50,
          serviceUuids: [],
          manufacturerIds: [],
        ),
      ),
      isFalse,
    );
    expect(IqAdapterSpec.requireVerified, throwsA(isA<TransportException>()));
  });

  group('A connect that does not complete', () {
    test(
      'timed-out connect is cancelled at the radio, not left pending',
      () async {
        final gw = FakeBleGateway(services: elmProfileServices())
          ..connectError = TimeoutException('connect timed out');
        final t = BleElmTransport(
          gateway: gw,
          deviceId: 'dev',
          deviceName: 'IQ',
          log: DiagnosticLog(),
        );
        await expectLater(
          t.open(),
          throwsA(
            isA<TransportException>().having(
              (e) => e.failure,
              'failure',
              TransportFailure.connectFailed,
            ),
          ),
        );
        // Without this the OS keeps trying and the phone connects later,
        // silently, behind the app's back.
        expect(gw.disconnectCalls, 1);
        expect(t.state, LinkState.disconnected);
      },
    );

    test('closing while the connect is in flight stops the attempt', () async {
      final gate = Completer<void>();
      final gw = FakeBleGateway(services: elmProfileServices())
        ..connectGate = gate;
      final t = BleElmTransport(
        gateway: gw,
        deviceId: 'dev',
        deviceName: 'IQ',
        log: DiagnosticLog(),
      );
      final failed = expectLater(t.open(), throwsA(isA<TransportException>()));
      await Future<void>.delayed(Duration.zero);
      await t.close(); // attempt cancelled / superseded
      gate.complete(); // the radio connects after all
      await failed;
      // The late link is not used: no subscription, no writes.
      expect(gw.subscriptions, isEmpty);
      expect(gw.writes, isEmpty);
      expect(t.state, LinkState.disconnected);
    });
  });
}
