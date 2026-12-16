import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/device/discovered_device.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'fake_ble.dart';

/// A radio with an ELM327 behind it that remembers which device each
/// connect was for.
class _Radio extends FakeBleGateway {
  _Radio()
    : super(
        services: elmProfileServices(),
        elm: SimulatedElm327(
          vehicle: SimulatedVehicle.forScenario(
            SimulationScenario.healthyDriving,
            clock: () => DateTime(2026),
          ),
        ),
      );

  final List<String> asked = [];

  @override
  Future<void> connect(String deviceId, {Duration timeout = Duration.zero}) {
    asked.add(deviceId);
    return super.connect(deviceId, timeout: timeout);
  }
}

/// Records Wi-Fi and demo connects instead of opening them.
class _Recorder extends ConnectionController {
  _Recorder(SettingsRepository settings)
    : super(
        gateway: _Radio(),
        settings: settings,
        log: DiagnosticLog(),
        telemetry: Telemetry(log: DiagnosticLog()),
      );

  final List<String> made = [];

  @override
  Future<void> connectWifi(String host, int port) async {
    lastTarget = WifiTarget(host: host, port: port);
    made.add('wifi $host:$port');
  }

  @override
  Future<void> connectSimulated(SimulationScenario s) async {
    lastTarget = DemoTarget(s);
    made.add('demo ${s.name}');
  }
}

DiscoveredDevice _device(String id, String name) => DiscoveredDevice(
  id: id,
  name: name,
  rssi: -50,
  compatibility: DeviceCompatibility.documentedProfile,
  serviceUuids: const [],
  manufacturerIds: const [],
  lastSeen: DateTime(2026),
);

/// After "Connection failed", "Try again" goes back to the scanner that
/// failed – never quietly to a different, remembered one – and works for a
/// first-time failure too.
void main() {
  late _Radio radio;
  late SettingsRepository settings;
  late ConnectionController c;

  setUp(() {
    radio = _Radio();
    settings = SettingsRepository(MemoryDocumentStore());
    c = ConnectionController(
      gateway: radio,
      settings: settings,
      log: DiagnosticLog(),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
  });
  tearDown(() => c.disconnect());

  test('nothing to try again before the first attempt', () async {
    expect(c.lastTarget, isNull);
    await c.retryLast();
    expect(radio.asked, isEmpty);
    expect(c.phase, ConnectionPhase.idle);
  });

  test(
    'the scanner that failed is tried again, not the remembered one',
    () async {
      await settings.rememberDevice(
        const SavedDevice(
          kind: TransportKind.bleElm327,
          id: 'saved-iq',
          name: 'My IQ',
        ),
      );
      radio.connectError = Exception('out of range');
      await c.connectBle(_device('other-scanner', 'OBDII'));
      expect(c.phase, ConnectionPhase.failed);
      expect(c.lastTarget, const BleTarget(id: 'other-scanner', name: 'OBDII'));
      expect(c.lastTarget!.name, 'OBDII');

      radio.connectError = null;
      await c.retryLast();
      expect(radio.asked, ['other-scanner', 'other-scanner']);
      expect(c.isReady, isTrue);
      // Now it has worked, it is the one remembered.
      expect(settings.savedDevice?.id, 'other-scanner');
    },
  );

  test('a first-time failure can be tried again', () async {
    expect(settings.savedDevice, isNull);
    radio.connectError = Exception('busy');
    await c.connectBle(_device('first', 'OBDII'));
    expect(c.phase, ConnectionPhase.failed);
    expect(settings.savedDevice, isNull, reason: 'never identified');
    expect(c.lastTarget, isNotNull);

    radio.connectError = null;
    await c.retryLast();
    expect(radio.asked.last, 'first');
    expect(c.isReady, isTrue);
  });

  test('trying again checks Bluetooth first', () async {
    radio.connectError = Exception('lost');
    await c.connectBle(_device('first', 'OBDII'));
    final calls = radio.connectCalls;
    radio.availabilityValue = BleAvailability.poweredOff;
    await c.retryLast();
    expect(c.phase, ConnectionPhase.failed);
    expect(
      c.error,
      isA<TransportException>().having(
        (e) => e.failure,
        'failure',
        TransportFailure.bluetoothOff,
      ),
    );
    expect(radio.connectCalls, calls, reason: 'never reached the radio');
    expect(c.lastTarget, const BleTarget(id: 'first', name: 'OBDII'));
  });

  test('a remembered scanner that fails is tried again as itself', () async {
    radio.connectError = Exception('asleep');
    await c.connectSavedBle(
      const SavedDevice(
        kind: TransportKind.bleElm327,
        id: 'saved-iq',
        name: 'My IQ',
      ),
    );
    expect(c.lastTarget, const BleTarget(id: 'saved-iq', name: 'My IQ'));
    radio.connectError = null;
    await c.retryLast();
    expect(radio.asked.last, 'saved-iq');
    expect(c.isReady, isTrue);
  });

  test('Wi-Fi and the demo are tried again on the same target', () async {
    final r = _Recorder(SettingsRepository(MemoryDocumentStore()));
    await r.connectWifi('192.168.0.10', 35000);
    expect(r.lastTarget!.name, '192.168.0.10:35000');
    await r.retryLast();
    await r.connectSimulated(SimulationScenario.checkEngine);
    expect(r.lastTarget!.name, 'Check-engine light on');
    await r.retryLast();
    expect(r.made, [
      'wifi 192.168.0.10:35000',
      'wifi 192.168.0.10:35000',
      'demo checkEngine',
      'demo checkEngine',
    ]);
  });
}
