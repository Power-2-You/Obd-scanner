import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/device/discovered_device.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'fake_ble.dart';

/// The emulated ELM327, except that [silent] commands never get a reply.
class _QuietElm extends SimulatedElm327 {
  _QuietElm({required super.vehicle, required this.silent});

  final Set<String> silent;

  @override
  String process(String line) =>
      silent.contains(line.trim().toUpperCase()) ? '' : super.process(line);
}

/// The real connection pipeline over the fake radio. The supported-PID
/// requests wait 4 s each, so this runs on fake time.
void main() {
  testWidgets('a car that never answers one supported-PID range still '
      'connects, with that range unknown', (tester) async {
    final log = DiagnosticLog();
    final c = ConnectionController(
      gateway: FakeBleGateway(
        services: elmProfileServices(),
        elm: _QuietElm(
          vehicle: SimulatedVehicle.forScenario(
            SimulationScenario.healthyDriving,
            clock: () => DateTime(2026),
          ),
          silent: {'0140'},
        ),
      ),
      settings: SettingsRepository(MemoryDocumentStore()),
      log: log,
      telemetry: Telemetry(log: log),
    );
    final device = DiscoveredDevice(
      id: 'AA:BB:CC:DD:EE:FF',
      name: 'OBDII',
      rssi: -50,
      compatibility: DeviceCompatibility.documentedProfile,
      serviceUuids: const [],
      manufacturerIds: const [],
      lastSeen: DateTime(2026),
    );

    // Not awaited: a failed attempt closes the link's streams, which needs
    // the real event loop, so this would hang instead of failing.
    unawaited(c.connectBle(device));
    await tester.pump(const Duration(seconds: 30));

    expect(c.error, isNull);
    expect(c.phase, ConnectionPhase.ready);
    expect(c.steps.every((s) => s.state == ProgressState.done), isTrue);
    final supported = c.session!.supported;
    expect(supported.supports(Pids.rpm), isTrue);
    expect(supported.supports(Pids.fuelLevel), isTrue, reason: 'range 20');
    expect(supported.stateOf(Pids.moduleVoltage), SupportState.unknown);
    expect(supported.stateOf(Pids.odometer), SupportState.unknown);

    // Closing the link's streams needs the real event loop.
    await tester.runAsync(c.disconnect);
    expect(c.phase, ConnectionPhase.idle);
  });
}
