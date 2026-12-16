import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/device/discovered_device.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'fake_ble.dart';

/// A real [ConnectionController] wired to a fake radio that has an ELM327
/// emulator behind the documented FFF0 serial profile.
class ConnectionHarness {
  ConnectionHarness({
    DocumentStore? store,
    SimulationScenario scenario = SimulationScenario.healthyDriving,
  }) : gateway = FakeBleGateway(
         services: elmProfileServices(),
         elm: SimulatedElm327(
           vehicle: SimulatedVehicle.forScenario(
             scenario,
             clock: () => DateTime(2026),
           ),
         ),
       ),
       log = DiagnosticLog() {
    settings = SettingsRepository(store ?? MemoryDocumentStore());
    controller = ConnectionController(
      gateway: gateway,
      settings: settings,
      log: log,
      telemetry: Telemetry(log: log),
    );
  }

  final FakeBleGateway gateway;
  final DiagnosticLog log;
  late final SettingsRepository settings;
  late final ConnectionController controller;

  static const deviceId = 'AA:BB:CC:DD:EE:FF';

  DiscoveredDevice get device => DiscoveredDevice(
    id: deviceId,
    name: 'OBDII',
    rssi: -50,
    compatibility: DeviceCompatibility.documentedProfile,
    serviceUuids: const [],
    manufacturerIds: const [],
    lastSeen: DateTime.now(),
  );

  SavedDevice get saved => const SavedDevice(
    kind: TransportKind.bleElm327,
    id: deviceId,
    name: 'OBDII',
  );
}
