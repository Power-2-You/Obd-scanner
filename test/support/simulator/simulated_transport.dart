import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_profiles.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';

import 'simulated_elm327.dart';
import 'simulated_vehicle.dart';

export 'simulated_vehicle.dart';

/// Connects the app to a simulated car. It presents itself as an ordinary
/// Bluetooth scanner, so the app under test behaves as with a real one.
extension SimulatedConnection on ConnectionController {
  Future<void> connectSimulated(SimulationScenario scenario) =>
      // Only tests can reach this file.
      // ignore: invalid_use_of_visible_for_testing_member
      connectTransport(
        TransportTarget(
          name: SimulatedTransport.scannerName,
          create: () => SimulatedTransport(scenario: scenario),
        ),
      );
}

/// Transport backed by [SimulatedElm327]. Responses are delivered in 20-byte
/// chunks with realistic latency, mimicking BLE notifications, so the framer
/// and command queue are exercised exactly as with real hardware.
class SimulatedTransport extends BaseTransport implements BatteryTestDriving {
  SimulatedTransport({
    required SimulationScenario scenario,
    this.latency = const Duration(milliseconds: 45),
    this.searchDelay = const Duration(milliseconds: 1200),
    this.chunkSize = 20,
    DateTime Function()? clock,
  }) : device = SimulatedElm327(
         vehicle: SimulatedVehicle.forScenario(scenario, clock: clock),
       );

  final SimulatedElm327 device;
  final Duration latency;
  final Duration searchDelay;
  final int chunkSize;
  final StringBuffer _line = StringBuffer();
  Future<void> _outbox = Future.value();

  static const String simulatedDeviceId =
      'C1D2E3F4-0000-4000-8000-000000000001';
  static const String scannerName = 'OBDII';

  @override
  BatteryTestDriver driveBatteryTest(DateTime Function() clock) =>
      device.vehicle.beginBatteryTest(clock: clock);

  @override
  TransportKind get kind => TransportKind.bleElm327;

  @override
  TransportDetails get details => TransportDetails(
    kind: TransportKind.bleElm327,
    deviceId: simulatedDeviceId,
    deviceName: scannerName,
    profileName: BleProfiles.documented.first.name,
    profileSource: BleProfiles.documented.first.source,
  );

  @override
  bool get carriesElmSerial => state == LinkState.connected;

  @override
  Future<void> open({Duration timeout = const Duration(seconds: 10)}) async {
    setState(LinkState.connecting);
    await Future<void>.delayed(latency * 4);
    setState(LinkState.connected);
  }

  @override
  Future<void> write(Uint8List data) async {
    if (state != LinkState.connected) {
      throw StateError('Simulated scanner not connected');
    }
    for (final ch in latin1.decode(data).split('')) {
      if (ch == '\r') {
        final cmd = _line.toString();
        _line.clear();
        _respond(cmd);
      } else {
        _line.write(ch);
      }
    }
  }

  void _respond(String cmd) {
    final slow = device.willSearch(cmd);
    final text = device.process(cmd);
    final bytes = latin1.encode(text);
    _outbox = _outbox.then((_) async {
      await Future<void>.delayed(slow ? searchDelay : latency);
      for (var i = 0; i < bytes.length; i += chunkSize) {
        if (state != LinkState.connected) return;
        final end = (i + chunkSize).clamp(0, bytes.length);
        emit(Uint8List.fromList(bytes.sublist(i, end)));
        if (latency > Duration.zero) await Future<void>.delayed(Duration.zero);
      }
    });
  }

  @override
  Future<void> close() async {
    setState(LinkState.disconnecting);
    await Future<void>.delayed(latency);
    setState(LinkState.disconnected);
  }
}
