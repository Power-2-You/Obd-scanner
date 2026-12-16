import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';

import 'test_support.dart';

/// `ATRV`: the scanner's own reading of the battery feed at the port.
void main() {
  Future<(Elm327Session, ScriptedElm)> session(
    List<String?> replies, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final t = ScriptedElm({...handshake(), 'ATRV': replies});
    final s = await readySession(
      t,
      timeout: timeout,
      resync: const Duration(milliseconds: 20),
    );
    return (s, t);
  }

  bool logged(Elm327Session s, String text) =>
      s.log.entries.any((e) => e.message.contains(text));

  final timedOut = throwsA(
    isA<ObdException>().having((e) => e.failure, 'failure', ObdFailure.timeout),
  );

  test('reads the voltage the scanner reports', () async {
    final (s, _) = await session(['12.6V\r\r>']);
    expect(await s.readAdapterVoltage(), 12.6);
    expect(
      await s.readAdapterVoltage(timeout: const Duration(milliseconds: 300)),
      12.6,
    );
  });

  test('a timeout bounds the wait for that one reply', () async {
    final (s, t) = await session([null]); // the reply never comes
    final sw = Stopwatch()..start();
    await expectLater(
      s.readAdapterVoltage(timeout: const Duration(milliseconds: 60)),
      timedOut,
    );
    expect(
      sw.elapsed,
      lessThan(const Duration(seconds: 1)),
      reason: 'not the channel’s 2 s default',
    );
    expect(logged(s, 'Timeout after 60 ms waiting for ATRV'), isTrue);
    expect(t.written.where((c) => c == 'ATRV'), hasLength(1));
  });

  test('without one, the channel’s default applies as before', () async {
    final (s, _) = await session([
      null,
    ], timeout: const Duration(milliseconds: 120));
    await expectLater(s.readAdapterVoltage(), timedOut);
    expect(logged(s, 'Timeout after 120 ms waiting for ATRV'), isTrue);
  });
}
