import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/guide_facts.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';

import '../support/simulator/simulated_transport.dart';

import '../obd/test_support.dart';
import '../transport/connection_harness.dart';

// CAN 11-bit, headers on, spaces off.
const _twoStored = '7E80643020301042000\r\r>'; // 43 02 P0301 P0420
const _nonePending = '7E80247000000000000\r\r>'; // 47 00
const _monitorMilOn3 = '7E80641018307650000\r\r>'; // MIL on, 3 DTCs

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('condition not met in ${ms}ms');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A scan that has read the codes and is waiting on permanent codes, which
/// never answer.
Map<String, List<String?>> _slowScan() => {
  ...handshake(),
  '03': [_twoStored],
  '07': [_nonePending],
  '0101': [_monitorMilOn3],
  '0A': [null],
};

void main() {
  test('a scan never carries over to the next car', () async {
    final h = ConnectionHarness();
    final faults = FaultScanController(
      connection: h.controller,
      telemetry: Telemetry(log: h.log),
    );
    final live = LiveDataController(
      connection: h.controller,
      settings: h.settings,
      log: h.log,
    );
    addTearDown(() {
      live.dispose();
      faults.dispose();
    });

    await h.controller.connectSimulated(SimulationScenario.healthyDriving);
    await faults.scan();

    // Then a scanner plugged into another car.
    await h.controller.connectBle(h.device);
    expect(h.controller.isReady, isTrue);
    expect(faults.hasResult, isFalse);

    await live.refreshOnce();
    expect(live.readings, isNotEmpty);
    final facts = GuideFacts.capture(
      connection: h.controller,
      faults: faults,
      live: live,
    );
    expect(facts.stored, isEmpty);
    final report = ReportBuilder.snapshot(
      connection: h.controller,
      faults: faults,
      live: live,
    );
    expect(report.storedCodes, isEmpty);

    await faults.scan();
    expect(faults.hasResult, isTrue);
  });

  test('a scan still running when the next connection starts keeps '
      'nothing', () async {
    final t = ScriptedElm(_slowScan());
    final c = readyConnection(await readySession(t));
    final faults = FaultScanController(
      connection: c,
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    addTearDown(faults.dispose);
    final scanning = faults.scan();
    await until(() => t.written.contains('0A'));
    // Meanwhile the user connects another scanner.
    c
      ..phase = ConnectionPhase.connecting
      ..notifyListeners()
      ..phase = ConnectionPhase.ready
      ..notifyListeners();
    await scanning;
    expect(faults.scanning, isFalse);
    expect(faults.hasResult, isFalse, reason: 'not the new car’s codes');
    expect(faults.allCodes, isEmpty);
    expect(faults.scannedAt, isNull);
    expect(faults.error, isNull);
  });

  test('a scan keeps what it read when the link goes before it ends', () async {
    final t = ScriptedElm(_slowScan());
    final c = readyConnection(await readySession(t))..transport = t;
    final faults = FaultScanController(
      connection: c,
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    addTearDown(faults.dispose);
    final scanning = faults.scan();
    await until(() => t.written.contains('0A'));
    // The user disconnects part-way.
    c
      ..transport = null
      ..phase = ConnectionPhase.idle
      ..notifyListeners();
    await scanning;
    expect(faults.hasResult, isTrue, reason: 'what was read stays');
    expect(faults.allCodes.map((x) => x.code), ['P0301', 'P0420']);
  });
}
