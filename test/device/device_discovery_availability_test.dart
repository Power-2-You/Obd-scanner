import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/config/app_config.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/device/bluetooth_status.dart';
import 'package:my_garage_hero_iq/device/device_discovery.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';

import '../transport/fake_ble.dart';

/// A radio whose state can be pushed while the screen is open, and whose
/// state query can fail (iOS gives no state while its permission prompt is
/// up, and the plugin times out).
class _StateGateway extends FakeBleGateway {
  _StateGateway() : super(services: const []);

  final changes = StreamController<BleAvailability>.broadcast();
  Object? availabilityError;
  Object? scanError;

  @override
  Future<BleAvailability> availability() async {
    final e = availabilityError;
    if (e != null) throw e;
    return super.availability();
  }

  @override
  Stream<BleAvailability> get availabilityChanges => changes.stream;

  @override
  Future<void> startScan({List<String> withServices = const []}) async {
    final e = scanError;
    if (e != null) throw e;
  }
}

void main() {
  test(
    'a state query that times out is "unknown", never "unsupported"',
    () async {
      final gw = _StateGateway()
        ..availabilityError = TimeoutException('no state from the radio');
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());

      expect(await d.refreshAvailability(), BleAvailability.unknown);
      expect(d.availability, BleAvailability.unknown);
      d.dispose();
    },
  );

  test(
    'a later state from the radio updates the screen and clears the error',
    () async {
      final gw = _StateGateway()
        ..availabilityValue = BleAvailability.poweredOff;
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());

      await d.start();
      expect(d.error, bluetoothBlockedMessage(BleAvailability.poweredOff));

      gw.changes.add(BleAvailability.poweredOn);
      await Future<void>.delayed(Duration.zero);

      expect(d.availability, BleAvailability.poweredOn);
      expect(d.error, isNull);
      d.dispose();
    },
  );

  test('a failed scan shows a plain message, not the exception text', () async {
    final gw = _StateGateway()
      ..scanError = Exception('PlatformException(ble, CBManager state 4)');
    final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());

    await d.start();
    expect(d.error, isNotNull);
    expect(d.error, isNot(contains('Exception')));
    expect(d.error, isNot(contains('CBManager')));
    d.dispose();
  });

  test('a disposed discovery ignores later radio states', () async {
    final gw = _StateGateway();
    final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
    d.dispose();
    expect(gw.changes.hasListener, isFalse);
  });

  test('a scan-start failure message survives a later radio state', () async {
    final gw = _StateGateway()..scanError = Exception('boom');
    final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
    await d.start();
    final shown = d.error;
    gw.changes.add(BleAvailability.poweredOn);
    await Future<void>.delayed(Duration.zero);
    expect(d.error, shown);
    d.dispose();
  });

  test(
    'after a denial, an in-between state keeps the Settings way out',
    () async {
      final gw = _StateGateway()..permissionError = Exception('denied');
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
      await d.start();
      expect(d.error, bluetoothPermissionMessage);
      expect(d.needsSettings, isTrue);

      for (final s in [BleAvailability.unknown, BleAvailability.unauthorized]) {
        gw.changes.add(s);
        await Future<void>.delayed(Duration.zero);
        expect(d.error, bluetoothPermissionMessage, reason: '$s');
        expect(d.needsSettings, isTrue, reason: '$s');
      }

      // Allowed in Settings and back: the radio reports it is on.
      gw.changes.add(BleAvailability.poweredOn);
      await Future<void>.delayed(Duration.zero);
      expect(d.error, isNull);
      expect(d.needsSettings, isFalse);
      d.dispose();
    },
  );

  test('Settings paths use the home-screen name iOS lists', () {
    expect(bluetoothPermissionMessage, contains('Settings › OBD2 Scanner'));
    expect(
      bluetoothBlockedMessage(BleAvailability.unauthorized),
      contains('Settings › OBD2 Scanner'),
    );
    expect(AppConfig.displayName, 'OBD2 Scanner');
    expect(bluetoothPermissionMessage, isNot(contains('Garage Hero')));
  });
}
