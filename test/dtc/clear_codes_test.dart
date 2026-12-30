import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../obd/test_support.dart';

const _noData = 'NO DATA\r\r>';
final _cleared = canReply([0x44]);
String _refused(int why) => canReply([0x7F, 0x04, why]);
final _rpm0 = canReply([0x41, 0x0C, 0, 0]);
final _rpm800 = canReply([0x41, 0x0C, 0x0C, 0x80]);
final _stored1 = canReply([0x43, 1, 0x03, 0x01]);
final _stored0 = canReply([0x43, 0]);
final _pending0 = canReply([0x47, 0]);
final _permanent1 = canReply([0x4A, 1, 0x04, 0x20]);

Map<String, List<String?>> _car(Map<String, List<String?>> over) => {
  ...handshake(),
  '010C': [_rpm0],
  '03': [_stored1, _stored0],
  '07': [_pending0],
  '0A': [_noData],
  '0101': [_noData],
  '04': [_cleared],
  ...over,
};

FaultScanController _controller(ConnectionController c) => FaultScanController(
  connection: c,
  telemetry: Telemetry(log: DiagnosticLog()),
  clearSettle: Duration.zero,
);

/// A scanned car, and what was sent to it.
Future<(FaultScanController, ScriptedElm)> _scanned(
  Map<String, List<String?>> over,
) async {
  final t = ScriptedElm(_car(over));
  final f = _controller(readyConnection(await readySession(t)));
  await f.scan();
  return (f, t);
}

int _sent(ScriptedElm t, String c) => t.written.where((w) => w == c).length;

Matcher _obd(ObdFailure f) =>
    throwsA(isA<ObdException>().having((e) => e.failure, 'failure', f));

void main() {
  group('channel', () {
    test('send refuses 04; sendClearCodes sends exactly 04, once', () async {
      final t = ScriptedElm({
        ...handshake(),
        '04': ['BUS BUSY\r\r>'],
      });
      final s = await readySession(t);
      await expectLater(s.channel.send('04'), _obd(ObdFailure.commandBlocked));
      expect(_sent(t, '04'), 0);
      await s.channel.sendClearCodes();
      expect(_sent(t, '04'), 1);
    });
  });

  group('session', () {
    Future<(Elm327Session, ScriptedElm)> session(String? reply) async {
      final t = ScriptedElm({
        ...handshake(),
        '04': [reply],
      });
      return (await readySession(t), t);
    }

    test('one or several modules confirm', () async {
      final two = '7E8014400000000000000\r7E9014400000000000000\r\r>';
      for (final r in [_cleared, two]) {
        final (s, _) = await session(r);
        expect(await s.clearDtcs(), ClearDtcsReply.accepted);
      }
    });

    test('one confirms and one refuses: accepted', () async {
      final (s, _) = await session(
        '7E8037F042200000000\r7E9014400000000000000\r\r>',
      );
      expect(await s.clearDtcs(), ClearDtcsReply.accepted);
    });

    test('"still working" and then a confirmation: accepted', () async {
      final (s, _) = await session(
        '7E8037F047800000000\r7E8014400000000000000\r\r>',
      );
      expect(await s.clearDtcs(), ClearDtcsReply.accepted);
    });

    test('refusals are typed', () async {
      final (a, _) = await session(_refused(0x22));
      await expectLater(a.clearDtcs(), _obd(ObdFailure.conditionsNotCorrect));
      final (b, _) = await session(_refused(0x11));
      await expectLater(b.clearDtcs(), _obd(ObdFailure.rejected));
      final (c, _) = await session('?\r\r>');
      await expectLater(c.clearDtcs(), _obd(ObdFailure.unsupported));
    });

    test('NO DATA, a bus error or only "still working": unconfirmed, '
        'never sent again', () async {
      for (final r in [_noData, 'CAN ERROR\r\r>', _refused(0x78)]) {
        final (s, t) = await session(r);
        expect(await s.clearDtcs(), ClearDtcsReply.unconfirmed, reason: r);
        expect(_sent(t, '04'), 1);
      }
    });

    testWidgets('silence: unconfirmed, never sent again', (tester) async {
      final made = session(null);
      await tester.pump(const Duration(seconds: 1));
      final (s, t) = await made;
      final result = s.clearDtcs();
      await tester.pump(const Duration(seconds: 11));
      expect(await result, ClearDtcsReply.unconfirmed);
      expect(_sent(t, '04'), 1);
    });
  });

  group('controller', () {
    test('clears, then shows what a new scan reads', () async {
      final (f, t) = await _scanned({});
      expect(f.allCodes, hasLength(1));
      expect(f.canClear, isTrue);
      final result = f.clearCodes();
      expect(f.clearing, isTrue);
      expect(f.canClear, isFalse);
      expect(await f.clearCodes(), isA<ClearFailed>(), reason: 'one at a time');
      expect(await result, isA<CodesCleared>());
      expect(f.clearing, isFalse);
      expect(f.allCodes, isEmpty);
      expect(_sent(t, '04'), 1);
      expect(t.written.indexOf('010C'), lessThan(t.written.indexOf('04')));
    });

    test('a fault that comes straight back is reported', () async {
      final (f, _) = await _scanned({
        '03': [_stored1],
      });
      final r = await f.clearCodes() as ClearedWithRemaining;
      expect(r.codes.single.code, 'P0301');
      expect(r.onlyPermanent, isFalse);
      expect(r.message, contains('1 code is still there'));
    });

    test('permanent codes stay', () async {
      final (f, _) = await _scanned({
        '0A': [_permanent1],
      });
      final r = await f.clearCodes() as ClearedWithRemaining;
      expect(r.codes.single.status, DtcStatus.permanent);
      expect(r.onlyPermanent, isTrue);
    });

    test('nothing is sent while the engine is running', () async {
      final (f, t) = await _scanned({
        '010C': [_rpm800],
      });
      expect(await f.clearCodes(), isA<ClearEngineRunning>());
      expect(_sent(t, '04'), 0);
      expect(f.allCodes, hasLength(1));
    });

    test('engine speed not reported: goes ahead', () async {
      for (final r in [
        _noData,
        canReply([0x7F, 0x01, 0x12]),
      ]) {
        final (f, _) = await _scanned({
          '010C': [r],
        });
        expect(await f.clearCodes(), isA<CodesCleared>(), reason: r);
      }
    });

    test('engine speed unreadable: nothing is sent', () async {
      for (final r in ['CAN ERROR\r\r>', null]) {
        final (f, t) = await _scanned({
          '010C': [r],
        });
        expect(await f.clearCodes(), isA<ClearFailed>(), reason: '$r');
        expect(_sent(t, '04'), 0);
      }
    });

    test('needs a connection and a scan', () async {
      final t = ScriptedElm(_car({}));
      final c = readyConnection(await readySession(t));
      final f = _controller(c);
      expect(await f.clearCodes(), isA<ClearFailed>());
      await f.scan();
      c.phase = ConnectionPhase.failed;
      expect(
        await f.clearCodes(),
        isA<ClearDisconnected>().having((r) => r.requestSent, 'sent', false),
      );
      expect(_sent(t, '04'), 0);
    });

    test('refused: the codes stay as they were', () async {
      final (f, _) = await _scanned({
        '04': [_refused(0x22)],
      });
      final r = await f.clearCodes();
      expect(r, isA<ClearRefused>());
      expect(r.message, contains('engine off'));
      expect(f.allCodes, hasLength(1));
    });

    test('no answer: not confirmed, and not said to be cleared', () async {
      final (f, _) = await _scanned({
        '04': [_noData],
      });
      expect(
        await f.clearCodes(),
        isA<ClearNotConfirmed>().having((r) => r.accepted, 'accepted', false),
      );
    });

    test('cleared but pending codes unreadable: not an all-clear', () async {
      final (f, _) = await _scanned({
        '07': [_pending0, _noData],
      });
      expect(
        await f.clearCodes(),
        isA<ClearNotConfirmed>().having((r) => r.accepted, 'accepted', true),
      );
    });

    test('cleared but the new scan fails: old codes are dropped', () async {
      final (f, _) = await _scanned({
        '03': [_stored1, 'UNABLE TO CONNECT\r\r>'],
      });
      expect(await f.clearCodes(), isA<ClearNotConfirmed>());
      expect(f.hasResult, isFalse);
      expect(f.error, isNotNull);
    });

    test('link lost: says whether the request had gone', () async {
      final (a, _) = await _scanned({
        '04': [ScriptedElm.dropLink],
      });
      expect(
        await a.clearCodes(),
        isA<ClearDisconnected>().having((r) => r.requestSent, 'sent', true),
      );
      final (b, t) = await _scanned({
        '010C': [ScriptedElm.dropLink],
      });
      expect(
        await b.clearCodes(),
        isA<ClearDisconnected>().having((r) => r.requestSent, 'sent', false),
      );
      expect(_sent(t, '04'), 0);
    });

    test('a scan asked for while clearing is ignored', () async {
      final (f, t) = await _scanned({});
      final result = f.clearCodes();
      await f.scan();
      await result;
      expect(_sent(t, '03'), 2, reason: 'the first scan and the re-scan');
    });
  });

  group('simulated car', () {
    Future<(FaultScanController, SimulatedVehicle)> car(
      SimulationScenario scenario,
    ) async {
      final log = DiagnosticLog();
      final t = SimulatedTransport(
        scenario: scenario,
        latency: Duration.zero,
        searchDelay: Duration.zero,
        clock: () => DateTime(2026, 1, 1, 9),
      );
      await t.open();
      final s = Elm327Session(
        channel: ElmChannel(transport: t, log: log),
        log: log,
      );
      await s.identify();
      await s.initialise();
      await s.discoverSupportedPids();
      final f = _controller(readyConnection(s));
      await f.scan();
      return (f, t.device.vehicle);
    }

    test('check-engine car: only its permanent code is left', () async {
      final (f, v) = await car(SimulationScenario.checkEngine);
      expect(await f.clearCodes(), isA<ClearEngineRunning>());
      v.engineOff = true;
      final r = await f.clearCodes() as ClearedWithRemaining;
      expect(r.codes.map((c) => c.code), ['P0420']);
      expect(r.onlyPermanent, isTrue);
      expect(f.monitor!.milOn, isFalse);
      expect(f.monitor!.dtcCount, 0);
      expect(f.monitor!.monitors.where((m) => m.complete), isEmpty);
      expect(f.freezeFrame, isNull);
      expect(f.sinceCleared!.distanceKm, 0);
      expect(f.sinceCleared!.warmUps, 0);
      expect(f.sinceCleared!.minutes, 0);
      expect(v.mode01(v.ecus.first, Pids.rpm), [0, 0]);
    });

    test('every module of a two-module and an older car clears', () async {
      for (final s in [
        SimulationScenario.multiModule,
        SimulationScenario.legacyIso9141,
      ]) {
        final (f, v) = await car(s);
        expect(f.allCodes, isNotEmpty);
        v.engineOff = true;
        expect(await f.clearCodes(), isA<CodesCleared>(), reason: s.name);
      }
    });

    test('a car set to refuse keeps its codes', () async {
      final (f, v) = await car(SimulationScenario.checkEngine);
      v
        ..engineOff = true
        ..refusesClear = true;
      expect(await f.clearCodes(), isA<ClearRefused>());
      expect(v.ecus.first.storedDtcs, isNotEmpty);
      expect(SimulatedElm327(vehicle: v).respond('04'), contains('7F 04 22'));
    });
  });
}
