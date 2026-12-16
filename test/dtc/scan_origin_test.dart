import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/guide_facts.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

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

/// The scripted scanner, presented as the app's demo scanner.
class _Demo extends ScriptedElm {
  _Demo(super.script);

  @override
  TransportKind get kind => TransportKind.simulated;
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
  test('a demo scan never labels the next, real car as simulated', () async {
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
    expect(h.controller.isSimulated, isTrue);
    await faults.scan();
    expect(faults.scannedSimulated, isTrue);

    // Then the IQ, plugged into a real car.
    await h.controller.connectBle(h.device);
    expect(h.controller.isReady, isTrue);
    expect(h.controller.isSimulated, isFalse);
    expect(faults.scannedSimulated, isNull);
    expect(faults.hasResult, isFalse);

    await live.refreshOnce();
    expect(live.readings, isNotEmpty);
    final facts = GuideFacts.capture(
      connection: h.controller,
      faults: faults,
      live: live,
    );
    expect(facts.simulated, isFalse);
    final report = ReportBuilder.snapshot(
      connection: h.controller,
      faults: faults,
      live: live,
    );
    expect(report.dataOrigin, 'live');
    expect(ReportBuilder.contextFor(report).dataOrigin, 'live');

    // Scanned for real, it says so.
    await faults.scan();
    expect(faults.hasResult, isTrue);
    expect(faults.scannedSimulated, isFalse);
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
    expect(faults.scannedSimulated, isNull);
    expect(faults.error, isNull);
  });

  test('a demo scan stays labelled as one when the link goes before it '
      'ends', () async {
    final t = _Demo(_slowScan());
    final c = readyConnection(await readySession(t))..transport = t;
    expect(c.isSimulated, isTrue);
    final faults = FaultScanController(
      connection: c,
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    addTearDown(faults.dispose);
    final scanning = faults.scan();
    await until(() => t.written.contains('0A'));
    // The user disconnects the demo scanner part-way.
    c
      ..transport = null
      ..phase = ConnectionPhase.idle
      ..notifyListeners();
    await scanning;
    expect(faults.hasResult, isTrue, reason: 'what was read stays');
    expect(faults.allCodes.map((x) => x.code), ['P0301', 'P0420']);
    expect(faults.scannedSimulated, isTrue);
  });
}
