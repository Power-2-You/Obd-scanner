import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/device/device_discovery.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';

import 'fake_ble.dart';

/// Counts how many times the scan stream is listened to and scans started.
class _ScanGateway extends FakeBleGateway {
  _ScanGateway() : super(services: const []);

  int scanListens = 0;
  int startScans = 0;
  Completer<void>? permissionGate;
  late final StreamController<BleScanHit> hits =
      StreamController<BleScanHit>.broadcast(onListen: () => scanListens++);

  @override
  Stream<BleScanHit> get scanResults => hits.stream;

  @override
  Future<void> startScan({List<String> withServices = const []}) async {
    startScans++;
  }

  @override
  Future<void> requestPermissions() async {
    await permissionGate?.future;
    return super.requestPermissions();
  }
}

void main() {
  test('a second tap while the first start is awaiting does nothing', () async {
    final gw = _ScanGateway()..permissionGate = Completer<void>();
    final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());

    final first = d.start();
    final second = d.start(); // the double tap
    gw.permissionGate!.complete();
    await Future.wait([first, second]);

    expect(gw.scanListens, 1, reason: 'one subscription, not two');
    expect(gw.startScans, 1);
    expect(d.scanning, isTrue);

    await d.stop();
    expect(d.scanning, isFalse);
    d.dispose();
  });

  test('start works again after a scan has been stopped', () async {
    final gw = _ScanGateway();
    final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
    await d.start();
    await d.stop();
    await d.start();
    expect(gw.startScans, 2);
    await d.stop();
    d.dispose();
  });

  group('Settings hint', () {
    test('denied permission asks for Settings and says so', () async {
      final gw = _ScanGateway()..permissionError = Exception('denied');
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
      await d.start();
      expect(d.needsSettings, isTrue);
      expect(d.error, contains('Open Settings'));
      expect(gw.startScans, 0);
      d.dispose();
    });

    test('Bluetooth access not allowed (reported by the radio) too', () async {
      final gw = _ScanGateway()
        ..availabilityValue = BleAvailability.unauthorized;
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
      await d.start();
      expect(d.needsSettings, isTrue);
      expect(d.error, contains('Open Settings'));
      d.dispose();
    });

    test('Bluetooth simply switched off does not', () async {
      final gw = _ScanGateway()..availabilityValue = BleAvailability.poweredOff;
      final d = DeviceDiscovery(gateway: gw, log: DiagnosticLog());
      await d.start();
      expect(d.needsSettings, isFalse);
      expect(d.error, contains('turned off'));
      d.dispose();
    });
  });

  test('the shareable log never names Bluetooth devices that are not scanners', () async {
    // People share this log with support. Bystanders' phones and headphones
    // ("Jane Smith's iPhone") must not end up in it.
    final gw = _ScanGateway();
    final log = DiagnosticLog();
    final d = DeviceDiscovery(gateway: gw, log: log);
    await d.start();
    gw.hits.add(
      const BleScanHit(
        deviceId: 'AA:BB:CC:DD:EE:01',
        name: "Jane Smith's iPhone",
        rssi: -60,
        serviceUuids: [],
        manufacturerIds: [],
      ),
    );
    gw.hits.add(
      const BleScanHit(
        deviceId: 'AA:BB:CC:DD:EE:02',
        name: 'OBDII',
        rssi: -50,
        serviceUuids: [],
        manufacturerIds: [],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final text = log.exportText();
    expect(text, isNot(contains('Jane Smith')));
    expect(text, contains('OBDII'), reason: 'scanner names help support');
    await d.stop();
    d.dispose();
  });
}
