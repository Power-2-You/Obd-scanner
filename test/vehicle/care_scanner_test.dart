import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import '../obd/test_support.dart';
import '../transport/connection_harness.dart';

/// Counts what is written under the care key.
class CountingStore extends MemoryDocumentStore {
  int careWrites = 0;

  @override
  Future<void> write(String key, Object json) {
    if (key == VehicleCareRepository.storageKey) careWrites++;
    return super.write(key, json);
  }
}

/// A connection whose state the test sets directly.
class _Connection extends ConnectionController {
  _Connection()
    : super(
        gateway: NullGateway(),
        settings: SettingsRepository(MemoryDocumentStore()),
        log: DiagnosticLog(),
        telemetry: Telemetry(log: DiagnosticLog()),
      );

  void set(ConnectionPhase p, {ObdTransport? link}) {
    phase = p;
    transport = link;
    notifyListeners();
  }
}

/// Live data whose odometer the test sets; [tick] is one polling cycle.
class _Live extends LiveDataController {
  _Live(ConnectionController c)
    : super(
        connection: c,
        settings: SettingsRepository(MemoryDocumentStore()),
        log: DiagnosticLog(),
      );

  double? odometer;

  @override
  double? freshValueByKey(String key) =>
      key == VehicleCareRepository.odometerKey ? odometer : null;

  void tick([double? km]) {
    if (km != null) odometer = km;
    notifyListeners();
  }
}

void main() {
  group('The odometer follows a real scanner', () {
    late CountingStore store;
    late VehicleRepository vehicles;
    late VehicleCareRepository care;
    late _Connection connection;
    late _Live live;
    late String active;
    var now = DateTime(2026, 10, 26, 8);

    setUp(() async {
      now = DateTime(2026, 10, 26, 8);
      store = CountingStore();
      vehicles = VehicleRepository(MemoryDocumentStore());
      active = (await vehicles.add(make: 'Toyota', model: 'HiLux')).id;
      care = VehicleCareRepository(
        store,
        clock: () => now,
        odometerSaveDelay: const Duration(milliseconds: 40),
      );
      await care.load();
      connection = _Connection();
      live = _Live(connection);
      care.bindScanner(live: live, connection: connection, vehicles: vehicles);
    });

    tearDown(() {
      care.dispose();
      live.dispose();
    });

    ObdTransport ble() => ScriptedElm(const {});

    test('a real scanner’s reading with nothing to judge it by is asked '
        'about, then kept as read from the car', () async {
      connection.set(ConnectionPhase.ready, link: ble());
      live.tick(48213.4);
      // Any car could be plugged in: nothing is saved until the person says.
      expect(care.profileFor(active).odometerKm, isNull);
      final check = care.carCheck!;
      expect(check.kind, CarCheckKind.confirm);
      expect(check.vehicleId, active);
      expect(check.km, 48213.4);

      await care.confirmCar();
      final p = care.profileFor(active);
      expect(p.odometerKm, 48213.4);
      expect(p.source, OdometerSource.readFromCar);
      expect(p.odometerAt, now);
      expect(care.carCheck, isNull);
    });

    test('demo (simulated) data never touches the record', () async {
      connection.set(
        ConnectionPhase.ready,
        link: SimulatedTransport(scenario: SimulationScenario.healthyDriving),
      );
      live.tick(48213.4);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(care.profileFor(active).odometerKm, isNull);
      expect(store.careWrites, 0);
    });

    test(
      'nothing is taken while not connected, or without a vehicle',
      () async {
        connection.set(ConnectionPhase.noVehicle, link: ble());
        live.tick(48213.4);
        expect(care.profileFor(active).odometerKm, isNull);

        await vehicles.remove(active);
        connection.set(ConnectionPhase.ready, link: ble());
        live.tick(48213.4);
        expect(care.profileFor(active).odometerKm, isNull);
      },
    );

    test('a lower reading never replaces a higher one', () async {
      await care.setOdometer(active, 60000);
      connection.set(ConnectionPhase.ready, link: ble());
      live.tick(48213.4);
      expect(care.profileFor(active).odometerKm, 60000);
      expect(care.profileFor(active).source, OdometerSource.manual);
    });

    test('the car corrects a lower typed-in reading once the person says it '
        'is this vehicle', () async {
      await care.setOdometer(active, 4821);
      connection.set(ConnectionPhase.ready, link: ble());
      live.tick(48213.4);
      // No drive since this morning explains it: a suggestion, not a write.
      expect(care.profileFor(active).odometerKm, 4821);
      expect(care.carCheck?.km, 48213.4);
      expect(care.carCheck?.savedKm, 4821);

      await care.confirmCar();
      expect(care.profileFor(active).odometerKm, 48213.4);
      expect(care.profileFor(active).source, OdometerSource.readFromCar);
    });

    test('a jump no drive explains is another car, and is ignored', () async {
      await care.setOdometer(active, 48000);
      connection.set(ConnectionPhase.ready, link: ble());
      live.tick(48213.4); // a believable drive on from the typed-in reading
      expect(care.profileFor(active).odometerKm, 48213.4);
      now = now.add(const Duration(hours: 5));
      live.tick(132878); // a different car on the same scanner
      expect(care.profileFor(active).odometerKm, 48213.4);
      expect(care.carCheck?.km, 132878, reason: 'asked about, not saved');
      live.tick(48390); // a believable drive
      expect(care.profileFor(active).odometerKm, 48390);
      expect(care.carCheck, isNull);
    });

    test(
      'saves are spread out while it changes, and flushed on disconnect',
      () async {
        // A reading typed in earlier, that the car's readings follow on from.
        await care.setOdometer(active, 48000);
        store.careWrites = 0;
        var notified = 0;
        care.addListener(() => notified++);
        connection.set(ConnectionPhase.ready, link: ble());
        for (var i = 0; i < 10; i++) {
          live.tick(48213 + i * 0.1);
        }
        // Tenths of a kilometre do not rebuild screens or touch the disk yet.
        expect(notified, 1);
        expect(store.careWrites, 0);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(store.careWrites, 1);

        live.tick(48214.6);
        expect(notified, 2);
        connection.set(ConnectionPhase.idle);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(store.careWrites, 2, reason: 'saved when the scanner went away');

        final again = VehicleCareRepository(store);
        await again.load();
        expect(again.profileFor(active).odometerKm, 48214.6);
        expect(again.profileFor(active).source, OdometerSource.readFromCar);
      },
    );
  });

  test(
    'end to end: the odometer a real scanner reads lands in the garage',
    () async {
      // A real Bluetooth connection (fake radio) to an emulated ELM327 in a
      // car whose odometer reads 48,213 km. Its VIN is the one saved for the
      // vehicle, so the reading is known to be this vehicle's.
      final h = ConnectionHarness();
      final vehicles = VehicleRepository(MemoryDocumentStore());
      final v = await vehicles.add(
        make: 'Toyota',
        model: 'Corolla',
        vin: 'MGHDEM00000000001',
      );
      final care = VehicleCareRepository(MemoryDocumentStore());
      await care.load();
      final live = LiveDataController(
        connection: h.controller,
        settings: SettingsRepository(MemoryDocumentStore())
          ..pollingIntervalMs = 5,
        log: DiagnosticLog(),
      );
      care.bindScanner(
        live: live,
        connection: h.controller,
        vehicles: vehicles,
      );
      addTearDown(() {
        live.stop();
        live.dispose();
        care.dispose();
      });

      await h.controller.connectBle(h.device);
      expect(h.controller.isReady, isTrue);
      expect(h.controller.isSimulated, isFalse);
      live.start();
      final end = DateTime.now().add(const Duration(seconds: 30));
      while (care.profileFor(v.id).odometerKm == null &&
          DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(live.freshValue(Pids.odometer), 48213);
      expect(care.profileFor(v.id).odometerKm, 48213);
      expect(care.profileFor(v.id).source, OdometerSource.readFromCar);
      expect(care.carCheck, isNull, reason: 'nothing to ask: the VIN matches');
    },
    // Real timers on a busy machine: the whole suite runs in parallel.
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
