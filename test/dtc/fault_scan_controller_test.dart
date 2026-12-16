import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';

// CAN 11-bit, headers on, spaces off.
const _noData = 'NO DATA\r\r>';
const _monitorMilOn3 = '7E80641018307650000\r\r>'; // MIL on, 3 DTCs
const _monitorMilOn0 = '7E80641018007650000\r\r>'; // MIL on, 0 DTCs
const _monitorMilOff0 = '7E80641010007650000\r\r>'; // MIL off, 0 DTCs
const _twoStored = '7E80643020301042000\r\r>'; // 43 02 P0301 P0420
const _oneStored = '7E80643010301000000\r\r>'; // 43 01 P0301
const _noneStored = '7E80243000000000000\r\r>'; // 43 00
const _onePending = '7E80447010302000000\r\r>'; // 47 01 P0302
const _nonePending = '7E80247000000000000\r\r>'; // 47 00

Future<FaultScanController> controller(
  Map<String, List<String?>> vehicle,
) async {
  final t = ScriptedElm({...handshake(), ...vehicle});
  final s = await readySession(t);
  final log = DiagnosticLog();
  return FaultScanController(
    connection: readyConnection(s),
    telemetry: Telemetry(log: log),
  );
}

void main() {
  group('Slow or silent modules are never reported as "no codes"', () {
    test('MIL on, monitor says 3 codes, modes 03/07 get no answer', () async {
      final f = await controller({
        '03': [_noData],
        '07': [_noData],
        '0101': [_monitorMilOn3],
      });
      await f.scan();

      expect(f.error, isNull);
      expect(f.hasResult, isTrue);
      expect(f.stored!.answered, isFalse);
      expect(f.pending!.answered, isFalse);
      expect(f.state, FaultScanState.unreadable);
      expect(f.storedCount, isNull); // unknown, not zero
      expect(f.allCodes, isEmpty);
      expect(f.monitor!.milOn, isTrue);
      expect(
        f.crossChecks.single,
        allOf(contains('3 stored codes'), contains('could not be read')),
      );
    });

    test('NO DATA is asked again once before giving up', () async {
      final t = ScriptedElm({
        ...handshake(),
        '03': [_noData, _twoStored],
        '07': [_noData, _onePending],
        '0101': [_monitorMilOn3],
      });
      final s = await readySession(t);
      final f = FaultScanController(
        connection: readyConnection(s),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      expect(t.written.where((w) => w == '03'), hasLength(2));
      expect(t.written.where((w) => w == '07'), hasLength(2));
      expect(f.state, FaultScanState.complete);
      expect(f.stored!.codes.map((c) => c.code), ['P0301', 'P0420']);
      expect(f.pending!.codes.map((c) => c.code), ['P0302']);
    });

    test('still silent after the retry: the second answer is final', () async {
      final t = ScriptedElm({
        ...handshake(),
        '03': [_noData],
        '07': [_noData],
        '0101': [_monitorMilOff0],
      });
      final s = await readySession(t);
      final f = FaultScanController(
        connection: readyConnection(s),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      expect(t.written.where((w) => w == '03'), hasLength(2));
      expect(f.state, FaultScanState.unreadable);
    });

    test(
      'a module that answers with zero codes is a real "no codes"',
      () async {
        final f = await controller({
          '03': [_noneStored],
          '07': [_nonePending],
          '0101': [_monitorMilOff0],
        });
        await f.scan();
        expect(f.stored!.answered, isTrue);
        expect(f.state, FaultScanState.complete);
        expect(f.storedCount, 0);
        expect(f.pendingCount, 0);
        expect(f.crossChecks, isEmpty);
      },
    );

    test(
      'stored answered but pending silent is only a partial result',
      () async {
        final f = await controller({
          '03': [_noneStored],
          '07': [_noData],
          '0101': [_monitorMilOff0],
        });
        await f.scan();
        expect(f.state, FaultScanState.storedOnly);
        expect(f.storedCount, 0);
        expect(f.pendingCount, isNull);
      },
    );
  });

  group('Monitor count is cross-checked against the codes read', () {
    test('fewer codes read than the vehicle reports', () async {
      final f = await controller({
        '03': [_oneStored],
        '07': [_nonePending],
        '0101': [_monitorMilOn3],
      });
      await f.scan();
      expect(f.state, FaultScanState.complete);
      expect(f.allCodes, hasLength(1));
      expect(
        f.crossChecks.single,
        allOf(contains('3 stored codes'), contains('only 1 could be read')),
      );
    });

    test('MIL on with no codes anywhere is not a clean result', () async {
      final f = await controller({
        '03': [_noneStored],
        '07': [_nonePending],
        '0101': [_monitorMilOn0],
      });
      await f.scan();
      expect(f.state, FaultScanState.complete);
      expect(f.crossChecks.single, contains('check-engine light is on'));
    });

    test('agreement raises nothing', () async {
      final f = await controller({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': ['7E80641018207650000\r\r>'], // MIL on, 2 DTCs
      });
      await f.scan();
      expect(f.crossChecks, isEmpty);
    });
  });

  test('a scan that fails part-way keeps the previous result intact', () async {
    final t = ScriptedElm({
      ...handshake(),
      '03': [_twoStored],
      // First scan answers; during the second the link drops at mode 07.
      '07': [_onePending, ScriptedElm.dropLink],
      '0101': [_monitorMilOn3],
    });
    final s = await readySession(t);
    final f = FaultScanController(
      connection: readyConnection(s),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await f.scan();
    final first = f.stored;
    expect(f.state, FaultScanState.complete);
    final scannedAt = f.scannedAt;

    await f.scan();
    expect(f.error, isNotNull);
    expect(f.stored, same(first)); // not half old, half new
    expect(f.scannedAt, scannedAt);
  });

  test('DtcReadResult.answered follows the responding modules', () {
    const silent = DtcReadResult(
      status: DtcStatus.stored,
      codes: [],
      respondingModules: [],
    );
    const answered = DtcReadResult(
      status: DtcStatus.stored,
      codes: [],
      respondingModules: ['ECU 7E8 (usually engine)'],
    );
    expect(silent.answered, isFalse);
    expect(answered.answered, isTrue);
  });

  test('not scanned yet', () async {
    final f = await controller({});
    expect(f.state, FaultScanState.notScanned);
    expect(f.storedCount, isNull);
    expect(f.crossChecks, isEmpty);
  });

  test('a link that drops mid-scan reports an error, no result', () async {
    final f = await controller({
      '03': [ScriptedElm.dropLink],
    });
    await f.scan();
    expect(f.error, isNotNull);
    expect(f.hasResult, isFalse);
    expect(f.state, FaultScanState.notScanned);
  });

  group('Since the codes were cleared', () {
    // Warm-ups 41, 1204 km, 1860 min; light on for 148 km / 312 min.
    final counters = {
      '0130': [
        canReply([0x41, 0x30, 0x29]),
      ],
      '0131': [
        canReply([0x41, 0x31, 0x04, 0xB4]),
      ],
      '014E': [
        canReply([0x41, 0x4E, 0x07, 0x44]),
      ],
      '0121': [
        canReply([0x41, 0x21, 0x00, 0x94]),
      ],
      '014D': [
        canReply([0x41, 0x4D, 0x01, 0x38]),
      ],
    };

    test('read after the codes, best effort', () async {
      final f = await controller({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': [_monitorMilOn3],
        '0A': [_noData], // no permanent codes reported
        ...counters,
        '020200': [_noData],
      });
      await f.scan();
      expect(f.error, isNull);
      final h = f.sinceCleared!;
      expect(h.warmUps, 41);
      expect(h.distanceKm, 1204);
      expect(h.minutes, 1860);
      expect(h.milDistanceKm, 148);
      expect(h.milMinutes, 312);
      expect(f.freezeFrame, isNull, reason: 'the vehicle has no frame');
    });

    test('parameters the vehicle lacks are skipped, never zero', () async {
      final t = ScriptedElm({
        ...handshake(),
        '03': [_noneStored],
        '07': [_nonePending],
        '0101': [_monitorMilOff0],
        '0A': [_noData],
        ...counters,
      });
      final s = await readySession(t);
      s.supported = SupportedPids(
        {0x01, 0x30, 0x31},
        queriedRanges: {0x00, 0x20, 0x40},
      );
      final f = FaultScanController(
        connection: readyConnection(s),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      expect(f.sinceCleared!.warmUps, 41);
      expect(f.sinceCleared!.distanceKm, 1204);
      expect(f.sinceCleared!.minutes, isNull);
      expect(f.sinceCleared!.milDistanceKm, isNull);
      expect(t.written, isNot(contains('014E')));
      expect(t.written, isNot(contains('0121')));
    });

    test('a scanner that stops answering never fails the scan', () async {
      final t = ScriptedElm({
        ...handshake(),
        '03': [_twoStored],
        '07': [_onePending],
        '0101': [_monitorMilOn3],
        // From the permanent codes on, nothing gets an answer at all.
      });
      final s = await readySession(t);
      final f = FaultScanController(
        connection: readyConnection(s),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      expect(f.error, isNull);
      expect(f.state, FaultScanState.complete);
      expect(f.allCodes, hasLength(3));
      expect(f.permanent, isNull);
      expect(f.sinceCleared, isNull);
      expect(f.freezeFrame, isNull);
      // Nothing more is asked once it has gone quiet.
      expect(t.written, isNot(contains('0130')));
      expect(t.written, isNot(contains('0131')));
      expect(t.written, isNot(contains('020200')));
      expect(s.log.entries.any((e) => e.message.contains('not read')), isTrue);
    });
  });

  group('Freeze frame in the scan', () {
    final frame = {
      '020200': [
        canReply([0x42, 0x02, 0x00, 0x03, 0x01]),
      ],
      '020000': [
        canReply([0x42, 0x00, 0x00, 0x00, 0x18, 0x00, 0x00]),
      ],
      '020C00': [
        canReply([0x42, 0x0C, 0x00, 0x21, 0x70]),
      ],
      '020D00': [
        canReply([0x42, 0x0D, 0x00, 0x3E]),
      ],
      '024200': [_noData],
    };

    test('read when stored codes are found', () async {
      final f = await controller({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': [_monitorMilOn3],
        '0A': [_noData],
        '0130': [_noData],
        '0131': [_noData],
        '014E': [_noData],
        '0121': [_noData],
        '014D': [_noData],
        ...frame,
      });
      await f.scan();
      expect(f.sinceCleared, isNull, reason: 'nothing reported');
      final ff = f.freezeFrame!;
      expect(ff.triggerCode, 'P0301');
      expect(ff.values, {Pids.rpm: 2140, Pids.speed: 62});
    });

    test('not asked for with the light off and no codes', () async {
      final t = ScriptedElm({
        ...handshake(),
        '03': [_noneStored],
        '07': [_onePending],
        '0101': [_monitorMilOff0],
        '0A': [_noData],
        '0130': [_noData],
        '0131': [_noData],
        '014E': [_noData],
        '0121': [_noData],
        '014D': [_noData],
        ...frame,
      });
      final f = FaultScanController(
        connection: readyConnection(await readySession(t)),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      expect(f.freezeFrame, isNull);
      expect(t.written, isNot(contains('020200')));
    });

    test('cleared when a new connection starts', () async {
      final f = await controller({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': [_monitorMilOn3],
        '0A': [
          canReply([0x4A, 0x01, 0x04, 0x20]), // P0420, also stored
        ],
        '0130': [
          canReply([0x41, 0x30, 0x29]),
        ],
        '0131': [_noData],
        '014E': [_noData],
        '0121': [_noData],
        '014D': [_noData],
        ...frame,
      });
      await f.scan();
      expect(f.sinceCleared, isNotNull);
      expect(f.freezeFrame, isNotNull);
      expect(f.permanentCount, 1);
      f.connection
        ..phase = ConnectionPhase.connecting
        ..notifyListeners();
      expect(f.sinceCleared, isNull);
      expect(f.freezeFrame, isNull);
      expect(f.permanent, isNull);
    });
  });

  group('Scans against the simulator', () {
    Future<FaultScanController> scanOf(SimulationScenario s) async {
      final f = FaultScanController(
        connection: readyConnection(await ready(s)),
        telemetry: Telemetry(log: DiagnosticLog()),
      );
      await f.scan();
      return f;
    }

    test('check-engine car: counters and the P0301 freeze frame', () async {
      final f = await scanOf(SimulationScenario.checkEngine);
      expect(f.state, FaultScanState.complete);
      final h = f.sinceCleared!;
      expect(
        (h.warmUps, h.distanceKm, h.minutes, h.milDistanceKm, h.milMinutes),
        (41, 1204.0, 1860, 148.0, 312),
      );
      expect(f.freezeFrame!.triggerCode, 'P0301');
      expect(f.freezeFrame!.value(Pids.rpm), 2140);
      expect(f.monitor!.allReady, isTrue);
    });

    test('recently cleared: no stored or pending codes, a permanent one kept, '
        'tests not finished, 12 km ago', () async {
      final f = await scanOf(SimulationScenario.recentlyCleared);
      expect(f.state, FaultScanState.complete);
      expect(f.storedCount, 0);
      expect(f.pendingCount, 0);
      expect(f.allCodes.map((c) => (c.code, c.status)), [
        ('P0420', DtcStatus.permanent),
      ]);
      expect(f.sinceCleared!.distanceKm, 12);
      expect(f.sinceCleared!.warmUps, 2);
      expect(f.sinceCleared!.minutes, 25);
      expect(f.monitor!.allReady, isFalse);
      expect(f.monitor!.notReadyCount, 4);
      expect(f.freezeFrame, isNull);
    });

    test('older car: nothing extra is reported', () async {
      final f = await scanOf(SimulationScenario.legacyIso9141);
      expect(f.allCodes.map((c) => c.code), ['P0442']);
      expect(f.permanentKnown, isFalse, reason: 'not reported, not "none"');
      expect(f.sinceCleared, isNull);
      expect(f.freezeFrame, isNull);
    });
  });
}
