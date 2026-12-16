import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/obd_protocol.dart';
import 'package:my_garage_hero_iq/obd/parsing/elm_reply.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

import 'test_support.dart';

const _rpmReply = '7E804410C1AF8000000\r\r>'; // 1726 rpm
const _speedReply = '7E803410D3200000000\r\r>'; // 50 km/h

bool _answersSpeed(ElmReply r) =>
    r.lines.any((l) => l.replaceAll(' ', '').contains('410D'));

void main() {
  group('Reply matching', () {
    test(
      'a late reply to an earlier request is dropped, not returned',
      () async {
        final t = ScriptedElm({
          '010C': [null],
          '010D': [null],
        });
        await t.open();
        final ch = ElmChannel(
          transport: t,
          log: DiagnosticLog(),
          resyncWindow: const Duration(milliseconds: 10),
        );
        await expectLater(
          ch.send(
            '010C',
            timeout: const Duration(milliseconds: 30),
            accept: (r) => r.lines.any((l) => l.contains('410C')),
          ),
          throwsA(
            isA<ObdException>().having(
              (e) => e.failure,
              'failure',
              ObdFailure.timeout,
            ),
          ),
        );

        final next = ch.send(
          '010D',
          timeout: const Duration(seconds: 2),
          accept: _answersSpeed,
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(t.written, ['010C', '010D']);
        t.inject(_rpmReply); // the answer to 010C finally turns up…
        await Future<void>.delayed(const Duration(milliseconds: 10));
        t.inject(_speedReply); // …before the real answer to 010D
        final reply = await next;
        expect(reply.lines.single, contains('410D'));
      },
    );

    test('replies with no data always pass through', () async {
      final t = ScriptedElm({
        '010C': ['NO DATA\r\r>'],
      });
      await t.open();
      final ch = ElmChannel(transport: t, log: DiagnosticLog());
      final reply = await ch.send('010C', accept: (_) => false);
      expect(reply.status, ElmStatus.noData);
    });

    test('a predicate that throws never withholds a reply', () async {
      final t = ScriptedElm({
        '010C': [_rpmReply],
      });
      await t.open();
      final ch = ElmChannel(transport: t, log: DiagnosticLog());
      final reply = await ch.send('010C', accept: (_) => throw StateError('x'));
      expect(reply.isOk, isTrue);
    });

    test('the wait for a late prompt after a timeout is bounded at 4 s', () {
      final ch = ElmChannel(transport: ScriptedElm({}), log: DiagnosticLog());
      expect(ch.resyncWindow, const Duration(seconds: 4));
    });
  });

  group('Session reads are matched to their request', () {
    test('late RPM answer is not read as the speed value', () async {
      final t = ScriptedElm({
        ...handshake(),
        '010C': [null],
        '010D': [null],
      });
      final s = await readySession(
        t,
        timeout: const Duration(milliseconds: 250),
        resync: const Duration(milliseconds: 20),
      );
      await expectLater(
        s.readPid(Pids.rpm),
        throwsA(
          isA<ObdException>().having(
            (e) => e.failure,
            'failure',
            ObdFailure.timeout,
          ),
        ),
      );

      final speed = s.readPid(Pids.speed);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      t.inject(_rpmReply); // late answer to the earlier RPM request
      await Future<void>.delayed(const Duration(milliseconds: 10));
      t.inject(_speedReply);
      final r = await speed;
      expect(r.status, ReadingStatus.live);
      expect(r.value, 50);
    });
  });

  group('0100 handling', () {
    Future<Elm327Session> session(String reply) => readySession(
      ScriptedElm({
        ...handshake(),
        '0100': [reply],
        'ATDPN': ['A6\r\r>'],
      }),
    );

    test(
      'a reply with no 41 00 frame is malformed, not "nothing supported"',
      () async {
        // A truncated frame: data lines, but no usable 41 00 bitmap.
        final s = await session('7E8064100BE3FA8\r\r>');
        await expectLater(
          s.discoverSupportedPids(),
          throwsA(
            isA<ObdException>().having(
              (e) => e.failure,
              'failure',
              ObdFailure.malformedResponse,
            ),
          ),
        );
        expect(s.supported.pids, isEmpty);
        expect(s.supported.knows(Pids.rpm), isFalse);
      },
    );

    test('garbage text is malformed too', () async {
      final s = await session('GARBAGE\r\r>');
      await expectLater(
        s.discoverSupportedPids(),
        throwsA(
          isA<ObdException>().having(
            (e) => e.failure,
            'failure',
            ObdFailure.malformedResponse,
          ),
        ),
      );
    });

    test('a valid reply still works', () async {
      final s = await session('7E8064100BE3FA812\r\r>');
      final pids = await s.discoverSupportedPids();
      expect(s.protocol, ObdProtocol.can11x500);
      expect(pids.supports(Pids.rpm), isTrue);
    });
  });
}
