import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

import 'discovery_and_freeze_frame_test.dart' show range, session;
import 'test_support.dart';

/// A supported-PID range that gets no answer at all (the request times out,
/// even after its retry) is left unknown – like NO DATA – instead of failing
/// a connection whose vehicle has already answered 0100.
///
/// Range requests wait 4 s each, so these run on fake time.
void main() {
  testWidgets('a silent range stays unknown; the ranges read are kept', (
    tester,
  ) async {
    final (t, s) = await session({
      '0100': [
        range(0x00, {0x0C, 0x0D, 0x20}),
      ],
      '0120': [
        range(0x20, {0x2F, 0x40}),
      ],
      '0140': [null], // never answers
    });
    final discovery = s.discoverSupportedPids();
    await tester.pump(const Duration(seconds: 20));
    final supported = await discovery;

    expect(supported.knows(Pids.rpm), isTrue);
    expect(supported.supports(Pids.rpm), isTrue);
    expect(supported.supports(Pids.fuelLevel), isTrue);
    expect(supported.stateOf(Pids.moduleVoltage), SupportState.unknown);
    expect(supported.stateOf(Pids.odometer), SupportState.unknown);
    expect(s.supported.supports(Pids.speed), isTrue, reason: 'kept');
    expect(t.written.where((c) => c == '0140'), hasLength(2), reason: 'retry');
    expect(t.written, isNot(contains('0160')));
    expect(
      s.log.entries.any((e) => e.message.contains('0140')),
      isTrue,
      reason: 'logged for the developer screen',
    );
  });

  testWidgets('the first request still decides whether the car answers', (
    tester,
  ) async {
    final (_, s) = await session({
      '0100': [null],
    });
    final discovery = s.discoverSupportedPids();
    final failed = expectLater(
      discovery,
      throwsA(
        isA<ObdException>().having(
          (e) => e.failure,
          'failure',
          ObdFailure.timeout,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 60));
    await failed;
  });

  testWidgets('a link that drops during a range request still fails', (
    tester,
  ) async {
    final (_, s) = await session({
      '0100': [
        range(0x00, {0x0C, 0x20}),
      ],
      '0120': [ScriptedElm.dropLink],
    });
    final discovery = s.discoverSupportedPids();
    final failed = expectLater(discovery, throwsA(isA<TransportException>()));
    await tester.pump(const Duration(seconds: 10));
    await failed;
  });
}
