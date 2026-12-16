import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/readiness.dart';
import 'package:my_garage_hero_iq/presentation/faults/used_car_check.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';

// CAN 11-bit, headers on, spaces off.
const _noData = 'NO DATA\r\r>';
const _twoStored = '7E80643020301042000\r\r>'; // 43 02 P0301 P0420
const _noneStored = '7E80243000000000000\r\r>'; // 43 00
const _nonePending = '7E80247000000000000\r\r>'; // 47 00
const _milOn2 = '7E80641018207650000\r\r>'; // light on, 2 codes
const _milOff0 = '7E80641010007650000\r\r>'; // light off, no codes
const _permanentP0420 = '7E8044A010420000000\r\r>'; // 4A 01 P0420
const _permanentNone = '7E8024A000000000000\r\r>'; // 4A 00
const _rejected = '7E8037F0A1100000000\r\r>'; // 7F 0A 11: not supported

/// Records what the app would count (and, with consent, send).
class _Sink implements TelemetrySink {
  final events = <(String, Map<String, Object>)>[];
  @override
  void event(String name, Map<String, Object> properties) =>
      events.add((name, properties));
  @override
  void error(Object error, StackTrace? stack, {String? context}) {}
}

Future<(FaultScanController, ScriptedElm)> scripted(
  Map<String, List<String?>> vehicle, {
  TelemetrySink sink = const NoopTelemetrySink(),
}) async {
  final t = ScriptedElm({...handshake(), ...vehicle});
  final s = await readySession(t);
  final log = DiagnosticLog();
  final f = FaultScanController(
    connection: readyConnection(s),
    telemetry: Telemetry(log: log, sink: sink),
  );
  return (f, t);
}

Future<FaultScanController> simulated(SimulationScenario scenario) async {
  final f = FaultScanController(
    connection: readyConnection(await ready(scenario)),
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  await f.scan();
  return f;
}

List<String> codes(Iterable<DiagnosticTroubleCode> list) => [
  for (final c in list) '${c.code} ${c.status.name}',
];

void main() {
  group('The simulator', () {
    List<String> reply(SimulationScenario s) {
      final elm = SimulatedElm327(vehicle: SimulatedVehicle.forScenario(s))
        ..headers = true
        ..spaces = false
        ..protocolSetting = 0;
      return elm.respond('0A').where((l) => l != 'SEARCHING...').toList();
    }

    test('check-engine and recently-cleared cars keep P0420', () {
      expect(reply(SimulationScenario.checkEngine), ['7E8044A010420000000']);
      expect(reply(SimulationScenario.recentlyCleared), [
        '7E8044A010420000000',
      ]);
    });

    test('a healthy car keeps none; an older ISO 9141 car answers NO DATA', () {
      expect(reply(SimulationScenario.healthyDriving), ['7E8024A000000000000']);
      expect(reply(SimulationScenario.turboDiesel), ['7E8024A000000000000']);
      expect(reply(SimulationScenario.legacyIso9141), ['NO DATA']);
    });
  });

  group('Reading them (mode 0A)', () {
    test('the check-engine car reports P0420 from the engine module', () async {
      final s = await ready(SimulationScenario.checkEngine);
      final r = await s.readDtcs(DtcStatus.permanent);
      expect(r.answered, isTrue);
      expect(codes(r.codes), ['P0420 permanent']);
      expect(r.codes.single.ecuLabel, contains('7E8'));
    });

    test('the older car answers NO DATA: not reported, asked once', () async {
      final s = await ready(SimulationScenario.legacyIso9141);
      final r = await s.readDtcs(DtcStatus.permanent);
      expect(r.answered, isFalse);
      expect(r.codes, isEmpty);
      expect(
        s.channel.history.where((x) => x.command == '0A'),
        hasLength(1),
        reason: 'mode 0A is not asked again on NO DATA',
      );
    });

    test('a rejection or a scanner that doesn’t know the request is not '
        'reported, never an error', () async {
      for (final answer in [_rejected, '?\r\r>']) {
        final t = ScriptedElm({
          ...handshake(),
          '0A': [answer],
        });
        final s = await readySession(t);
        final r = await s.readDtcs(DtcStatus.permanent);
        expect(r.answered, isFalse, reason: answer);
        expect(r.codes, isEmpty);
        expect(r.problems, isNotEmpty);
      }
    });
  });

  group('In the fault scan', () {
    test('check-engine car: P0420 is stored and permanent – listed once, '
        'both statuses kept', () async {
      final f = await simulated(SimulationScenario.checkEngine);
      expect(f.state, FaultScanState.complete);
      expect(f.permanentKnown, isTrue);
      expect(f.permanentCount, 1);
      expect(codes(f.permanentCodes), ['P0420 permanent']);
      expect(codes(f.allCodes), [
        'P0301 stored',
        'P0420 stored',
        'P0171 stored',
        'P0302 pending',
      ]);
      final p0420 = f.allCodes.firstWhere((c) => c.code == 'P0420');
      expect(f.isAlsoPermanent(p0420), isTrue);
      final p0301 = f.allCodes.firstWhere((c) => c.code == 'P0301');
      expect(f.isAlsoPermanent(p0301), isFalse);
    });

    test('recently cleared car: no stored codes, but P0420 is kept', () async {
      final f = await simulated(SimulationScenario.recentlyCleared);
      expect(f.state, FaultScanState.complete);
      expect(f.storedCount, 0);
      expect(f.pendingCount, 0);
      expect(f.permanentCount, 1);
      expect(codes(f.allCodes), ['P0420 permanent']);
      expect(f.isAlsoPermanent(f.allCodes.single), isFalse);
    });

    test('healthy car: a real "none"', () async {
      final f = await simulated(SimulationScenario.healthyDriving);
      expect(f.permanentKnown, isTrue);
      expect(f.permanentCount, 0);
      expect(f.allCodes, isEmpty);
    });

    test('older car: "not reported", never "none"', () async {
      final f = await simulated(SimulationScenario.legacyIso9141);
      expect(f.permanent, isNotNull);
      expect(f.permanent!.answered, isFalse);
      expect(f.permanentKnown, isFalse);
      expect(f.permanentCount, isNull);
      expect(f.permanentCodes, isEmpty);
      expect(codes(f.allCodes), ['P0442 stored']);
      expect(f.error, isNull);
    });

    test('read after the stored and pending codes', () async {
      final (f, t) = await scripted({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': [_milOn2],
        '0A': [_permanentP0420],
      });
      await f.scan();
      final order = [for (final c in t.written) c];
      expect(order.indexOf('0A'), greaterThan(order.indexOf('03')));
      expect(order.indexOf('0A'), greaterThan(order.indexOf('07')));
      expect(f.permanentCount, 1);
    });

    test('NO DATA, a rejection or "?" leave them unreported and the scan '
        'complete', () async {
      for (final answer in [_noData, _rejected, '?\r\r>']) {
        final (f, _) = await scripted({
          '03': [_noneStored],
          '07': [_nonePending],
          '0101': [_milOff0],
          '0A': [answer],
          '0130': [
            canReply([0x41, 0x30, 0x29]),
          ],
        });
        await f.scan();
        expect(f.error, isNull, reason: answer);
        expect(f.state, FaultScanState.complete);
        expect(f.permanentKnown, isFalse);
        expect(f.permanentCount, isNull);
        expect(f.allCodes, isEmpty);
        // The rest of the scan carries on.
        expect(f.sinceCleared?.warmUps, 41, reason: answer);
      }
    });

    test('a link that drops at the permanent-code request does not fail '
        'the scan', () async {
      final (f, t) = await scripted({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': [_milOn2],
        '0A': [ScriptedElm.dropLink],
      });
      await f.scan();
      expect(f.error, isNull);
      expect(f.hasResult, isTrue);
      expect(f.state, FaultScanState.complete);
      expect(codes(f.allCodes), ['P0301 stored', 'P0420 stored']);
      expect(f.permanent, isNull, reason: 'not read');
      expect(f.permanentKnown, isFalse);
      expect(t.written, isNot(contains('0130')), reason: 'nothing more asked');
    });

    test(
      'a scanner that goes quiet there does not fail the scan either',
      () async {
        final (f, t) = await scripted({
          '03': [_twoStored],
          '07': [_nonePending],
          '0101': [_milOn2],
          // 0A gets no answer at all.
        });
        await f.scan();
        expect(f.error, isNull);
        expect(f.state, FaultScanState.complete);
        expect(f.permanent, isNull);
        expect(t.written, isNot(contains('0130')));
        expect(
          f.connection.session!.log.entries.any(
            (e) => e.message.contains('Permanent codes not read'),
          ),
          isTrue,
        );
      },
    );

    test('a new connection clears them', () async {
      final f = await simulated(SimulationScenario.checkEngine);
      expect(f.permanent, isNotNull);
      f.connection
        ..phase = ConnectionPhase.connecting
        ..notifyListeners();
      expect(f.permanent, isNull);
      expect(f.allCodes, isEmpty);
    });

    test('the scan count still covers stored and pending codes only: '
        'nothing new is counted or sent', () async {
      final sink = _Sink();
      final (f, _) = await scripted({
        '03': [_noneStored],
        '07': [_nonePending],
        '0101': [_milOff0],
        '0A': [_permanentP0420],
      }, sink: sink);
      await f.scan();
      expect(f.allCodes, hasLength(1));
      final scan = sink.events.singleWhere((e) => e.$1 == 'dtc.scan');
      expect(scan.$2['count'], 0);
    });

    test('a car that reports none: known, and zero', () async {
      final (f, _) = await scripted({
        '03': [_noneStored],
        '07': [_nonePending],
        '0101': [_milOff0],
        '0A': [_permanentNone],
      });
      await f.scan();
      expect(f.permanentKnown, isTrue);
      expect(f.permanentCount, 0);
    });
  });

  group('Used-car check: the permanent-code signal', () {
    // Seven self-tests fitted, all finished.
    final ready7 = MonitorStatus.decode([0x00, 0x07, 0x65, 0x00]);

    test('not reported: said so, and nothing is claimed', () {
      final check = UsedCarCheck.evaluate(readiness: ready7);
      expect(check.permanent, isNull);
      expect(check.permanentValue, 'Not reported by this car');
      expect(check.permanentSummary, isNull);
      expect(check.hasPermanent, isFalse);
      expect(check.askTheSeller.join(), isNot(contains('permanent')));
    });

    test('none, when the car reported none', () {
      final check = UsedCarCheck.evaluate(readiness: ready7, permanent: []);
      expect(check.permanentValue, 'None');
      expect(check.permanentSummary, isNull);
      expect(check.hasPermanent, isFalse);
      expect(check.isCaution, isFalse);
    });

    test('kept with a stored code: clearing would not hide it', () {
      final check = UsedCarCheck.evaluate(
        readiness: ready7,
        sinceCleared: const ClearedHistory(distanceKm: 1204, warmUps: 41),
        codes: 4,
        permanent: ['P0420'],
        listed: ['P0301', 'P0420', 'P0171', 'P0302'],
      );
      expect(check.verdict, UsedCarVerdict.noSign, reason: 'beside it');
      expect(check.permanentValue, 'P0420');
      expect(check.unmatchedPermanent, isEmpty);
      expect(
        check.permanentSummary,
        'P0420 is also kept as a permanent code. Permanent codes stay until '
        'the car’s own self-tests confirm the fault is fixed, so clearing '
        'the codes wouldn’t hide it.',
      );
      expect(check.isCaution, isTrue);
      expect(check.askTheSeller.first, contains('fault codes listed above'));
      expect(check.askTheSeller.join(), isNot(contains('Was the fault')));
    });

    test('kept after a clear: a recent fault, hedged, and a question', () {
      final check = UsedCarCheck.evaluate(
        readiness: MonitorStatus.decode([0x00, 0x07, 0xE5, 0xA5]),
        sinceCleared: const ClearedHistory(distanceKm: 12, warmUps: 2),
        codes: 1,
        permanent: ['P0420'],
      );
      expect(check.verdict, UsedCarVerdict.recentlyCleared);
      expect(check.unmatchedPermanent, ['P0420']);
      final s = check.permanentSummary!;
      expect(s, contains('keeps a permanent code, P0420, with no stored code'));
      expect(
        s,
        contains(
          'stay until the car’s own self-tests confirm the fault is fixed, '
          'so it shows a recent fault even though the codes were cleared',
        ),
      );
      expect(s, contains('doesn’t prove the fault is still there'));
      expect(check.askTheSeller, [
        'Was the fault behind P0420 repaired, and has the car been driven '
            'enough since for its self-tests to confirm it?',
        'When were the fault codes last cleared, and why?',
        'Has the battery been changed, or any repairs done, in the last few '
            'weeks?',
        'Can I scan it again after it’s been driven for a few more days?',
      ]);
    });

    test('stored codes and a permanent one kept after a clear: both '
        'questions', () {
      final check = UsedCarCheck.evaluate(
        codes: 2,
        permanent: ['P0420'],
        listed: ['P0301'],
      );
      expect(check.askTheSeller.take(2), [
        'What’s been done about the fault codes listed above?',
        'Was the fault behind P0420 repaired, and has the car been driven '
            'enough since for its self-tests to confirm it?',
      ]);
    });

    test('the verdict itself is unchanged: the signal sits beside it', () {
      final none = UsedCarCheck.evaluate();
      final kept = UsedCarCheck.evaluate(permanent: ['P0420']);
      expect(kept.verdict, none.verdict);
      expect(kept.title, none.title);
      expect(kept.summary, none.summary);
      expect(kept.isCaution, isTrue);
    });

    test('several codes read naturally', () {
      final check = UsedCarCheck.evaluate(
        permanent: ['P0420', 'P0171', 'P0420'],
        listed: ['P0300'],
      );
      expect(check.permanent, ['P0420', 'P0171']);
      expect(check.permanentValue, 'P0420 and P0171');
      expect(
        check.permanentSummary,
        startsWith(
          'Your car keeps 2 permanent codes, P0420 and P0171, with no stored '
          'codes to match.',
        ),
      );
      expect(check.permanentSummary, contains('so they show a recent fault'));
      expect(
        check.askTheSeller,
        contains(
          'Were the faults behind P0420 and P0171 repaired, and has the car '
          'been driven enough since for its self-tests to confirm them?',
        ),
      );
    });
  });
}
