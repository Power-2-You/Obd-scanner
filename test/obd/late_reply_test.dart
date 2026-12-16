import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

import 'test_support.dart';

const _rpmReply = '7E804410C1AF8000000\r\r>'; // 1726 rpm

final _timedOut = throwsA(
  isA<ObdException>().having((e) => e.failure, 'failure', ObdFailure.timeout),
);

/// A scripted scanner that notes when each command was written.
class _Clocked extends ScriptedElm {
  _Clocked(super.script);

  final Stopwatch clock = Stopwatch()..start();
  final List<(String, Duration)> sent = [];

  @override
  Future<void> write(Uint8List data) {
    sent.add((String.fromCharCodes(data).trim(), clock.elapsed));
    return super.write(data);
  }

  /// Milliseconds from the first write of [a] to the last write of [b].
  int gap(String a, String b) {
    final first = sent.firstWhere((s) => s.$1 == a).$2;
    final next = sent.lastWhere((s) => s.$1 == b).$2;
    return (next - first).inMilliseconds;
  }
}

/// A session on [t] with the app's real channel settings: 3 s per reply
/// and up to 4 s for a late one.
Future<Elm327Session> _productionSession(ScriptedElm t) async {
  await t.open();
  final log = DiagnosticLog();
  final s = Elm327Session(
    channel: ElmChannel(transport: t, log: log),
    log: log,
  );
  await s.identify();
  await s.initialise();
  return s;
}

void main() {
  group('After a timeout, the wait for the late reply is bounded', () {
    test('a lost voltage reply in the starting dip costs about a second, '
        'not half a second and then 4 s more', () async {
      final t = _Clocked({
        ...handshake(),
        'ATRV': [null, '12.4V\r\r>'],
      });
      final s = await _productionSession(t);
      const crank = Duration(milliseconds: 500);
      final sw = Stopwatch()..start();
      await expectLater(s.readAdapterVoltage(timeout: crank), _timedOut);
      expect(await s.readAdapterVoltage(timeout: crank), 12.4);
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 2500)));
      expect(t.written.where((c) => c == 'ATRV'), hasLength(2));
      // 500 ms for the reply, then at most 500 ms for it to turn up late.
      expect(t.gap('ATRV', 'ATRV'), inInclusiveRange(950, 2500));
    });

    test('by twice the timed-out request\'s own timeout', () async {
      final t = _Clocked({
        '010C': [null],
        'ATI': ['ELM327 v1.5\r\r>'],
      });
      await t.open();
      final ch = ElmChannel(
        transport: t,
        log: DiagnosticLog(),
        resyncWindow: const Duration(seconds: 4),
      );
      await expectLater(
        ch.send('010C', timeout: const Duration(milliseconds: 100)),
        _timedOut,
      );
      await ch.send('ATI');
      expect(
        t.gap('010C', 'ATI'),
        inInclusiveRange(290, 2000),
        reason: '100 ms, then 200 ms – not the 4 s window',
      );
    });

    test('a request can bound it itself', () async {
      final t = _Clocked({
        '010C': [null],
        'ATI': ['ELM327 v1.5\r\r>'],
      });
      await t.open();
      final ch = ElmChannel(transport: t, log: DiagnosticLog());
      await expectLater(
        ch.send(
          '010C',
          timeout: const Duration(milliseconds: 300),
          resync: const Duration(milliseconds: 30),
        ),
        _timedOut,
      );
      await ch.send('ATI');
      expect(
        t.gap('010C', 'ATI'),
        inInclusiveRange(320, 750),
        reason: '300 ms, then 30 ms – not the default 600 ms',
      );
    });

    test('never longer than the channel\'s window', () async {
      final t = _Clocked({
        '010C': [null],
        'ATI': ['ELM327 v1.5\r\r>'],
      });
      await t.open();
      final ch = ElmChannel(
        transport: t,
        log: DiagnosticLog(),
        resyncWindow: const Duration(milliseconds: 150),
      );
      await expectLater(
        ch.send('010C', timeout: const Duration(milliseconds: 300)),
        _timedOut,
      );
      await ch.send('ATI');
      expect(
        t.gap('010C', 'ATI'),
        inInclusiveRange(440, 850),
        reason: '300 ms, then the 150 ms window – not 600 ms',
      );
    });

    test('a late reply inside the wait is still discarded', () async {
      final t = ScriptedElm({
        'ATRV': [null],
        'ATI': ['ELM327 v1.5\r\r>'],
      });
      await t.open();
      final ch = ElmChannel(transport: t, log: DiagnosticLog());
      await expectLater(
        ch.send('ATRV', timeout: const Duration(milliseconds: 50)),
        _timedOut,
      );
      t.inject('12.4V\r\r>'); // the lost reply turns up after all
      final r = await ch.send('ATI');
      expect(r.lines, ['ELM327 v1.5']);
    });
  });

  group('A reply later still is never read as another request\'s answer', () {
    test('the scanner\'s voltage is not taken for engine speed', () async {
      final t = ScriptedElm({
        ...handshake(),
        'ATRV': [null],
        '010C': [null],
      });
      final s = await readySession(
        t,
        timeout: const Duration(seconds: 2),
        resync: const Duration(milliseconds: 4000),
      );
      await expectLater(
        s.readAdapterVoltage(timeout: const Duration(milliseconds: 30)),
        _timedOut,
      );
      final rpm = s.readPid(Pids.rpm);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(t.written.last, '010C', reason: 'waited 30 ms, not 4 s');
      t.inject('12.4V\r\r>'); // the voltage, very late
      await Future<void>.delayed(const Duration(milliseconds: 10));
      t.inject(_rpmReply); // then engine speed's own answer
      final r = await rpm;
      expect(r.status, ReadingStatus.live);
      expect(r.value, 1726);
    });

    test('engine speed is not taken for the scanner\'s voltage', () async {
      final t = ScriptedElm({
        ...handshake(),
        '010C': [null],
        'ATRV': [null],
      });
      final s = await readySession(
        t,
        timeout: const Duration(milliseconds: 30),
        resync: const Duration(milliseconds: 20),
      );
      await expectLater(s.readPid(Pids.rpm), _timedOut);
      final volts = s.readAdapterVoltage(
        timeout: const Duration(milliseconds: 500),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(t.written.last, 'ATRV');
      t.inject(_rpmReply); // engine speed's answer, very late
      await Future<void>.delayed(const Duration(milliseconds: 10));
      t.inject('12.6V\r\r>'); // then the voltage
      expect(await volts, 12.6);
    });

    test('the scanner\'s own odd answers still come straight back', () async {
      Future<double?> voltage(String reply) async {
        final t = ScriptedElm({
          ...handshake(),
          'ATRV': [reply],
        });
        final s = await readySession(t, timeout: const Duration(seconds: 2));
        return s.readAdapterVoltage();
      }

      final sw = Stopwatch()..start();
      expect(await voltage('12.6 V\r\r>'), 12.6);
      expect(await voltage('12\r\r>'), isNull, reason: 'no unit: no reading');
      expect(await voltage('?\r\r>'), isNull);
      expect(
        sw.elapsed,
        lessThan(const Duration(milliseconds: 1900)),
        reason: 'none of them waited out the 2 s timeout',
      );
    });
  });
}
