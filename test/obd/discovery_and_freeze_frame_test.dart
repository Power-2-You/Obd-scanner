import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

import 'test_support.dart';

const _noData = 'NO DATA\r\r>';

/// The four bitmap bytes for [base] advertising [pids].
List<int> bitmap(int base, Set<int> pids) {
  final out = [0, 0, 0, 0];
  for (final p in pids) {
    final i = p - base - 1;
    if (i >= 0 && i < 32) out[i ~/ 8] |= 0x80 >> (i % 8);
  }
  return out;
}

String range(int base, Set<int> pids) =>
    canReply([0x41, base, ...bitmap(base, pids)]);

/// Engine (7E8) and transmission (7E9) answering the same request.
String twoModules(List<int> engine, List<int> transmission) =>
    canReply(engine).replaceAll('\r\r>', '\r') +
    canReply(transmission, header: 0x7E9);

Future<(ScriptedElm, Elm327Session)> session(
  Map<String, List<String?>> vehicle,
) async {
  final t = ScriptedElm({
    ...handshake(),
    'ATDPN': ['A6\r\r>'],
    ...vehicle,
  });
  return (t, await readySession(t));
}

void main() {
  group('Supported-PID discovery follows the whole chain', () {
    test('00 → 20 → 40 → 60 → 80 → A0 (odometer)', () async {
      final (t, s) = await session({
        '0100': [
          range(0x00, {0x0C, 0x0D, 0x20}),
        ],
        '0120': [
          range(0x20, {0x2F, 0x40}),
        ],
        '0140': [
          range(0x40, {0x42, 0x5E, 0x60}),
        ],
        '0160': [
          range(0x60, {0x63, 0x80}),
        ],
        '0180': [
          range(0x80, {0xA0}),
        ],
        '01A0': [
          range(0xA0, {0xA6}),
        ],
      });
      final supported = await s.discoverSupportedPids();
      expect(supported.queriedRanges, {0x00, 0x20, 0x40, 0x60, 0x80, 0xA0});
      for (final pid in [0x0C, 0x2F, 0x42, 0x5E, 0x63, 0xA6]) {
        expect(supported.supports(pid), isTrue, reason: Pids.hex(pid));
      }
      expect(supported.supports(0x5C), isFalse);
      expect(supported.knows(0x5C), isTrue, reason: 'known unsupported');
      expect(t.written, containsAllInOrder(['0120', '0140', '0160', '01A0']));
    });

    test(
      'a clear chain bit ends the chain: later ranges are unsupported',
      () async {
        final (t, s) = await session({
          '0100': [
            range(0x00, {0x0C, 0x20}),
          ],
          '0120': [
            range(0x20, {0x2F, 0x40}),
          ],
          '0140': [
            range(0x40, {0x42}),
          ], // nothing after 0x60
        });
        final supported = await s.discoverSupportedPids();
        expect(t.written, isNot(contains('0160')));
        expect(supported.knows(0x63), isTrue);
        expect(supported.supports(0x63), isFalse);
        expect(supported.knows(0xA6), isTrue);
        expect(supported.supports(0xA6), isFalse);
        final r = await s.readPid(Pids.odometer);
        expect(r.status, ReadingStatus.unsupported);
        expect(t.written, isNot(contains('01A6')), reason: 'never asked');
      },
    );

    test(
      'an unreadable range stays unknown, and so do the ones after',
      () async {
        final (_, s) = await session({
          '0100': [
            range(0x00, {0x0C, 0x20}),
          ],
          '0120': [
            range(0x20, {0x2F, 0x40}),
          ],
          '0140': [
            range(0x40, {0x42, 0x60}),
          ],
          '0160': [_noData],
        });
        final supported = await s.discoverSupportedPids();
        expect(supported.knows(0x42), isTrue);
        expect(supported.knows(0x63), isFalse);
        expect(supported.knows(0xA6), isFalse);
        expect(supported.stateOf(0xA6), SupportState.unknown);
      },
    );
  });

  group('Readiness from several modules', () {
    test(
      'codes add up; a test is ready only if no module says otherwise',
      () async {
        final (_, s) = await session({
          '0101': [
            twoModules(
              [0x41, 0x01, 0x81, 0x07, 0x65, 0x04],
              [0x41, 0x01, 0x81, 0x04, 0x01, 0x01],
            ),
          ],
        });
        final m = (await s.readMonitorStatus())!;
        expect(m.milOn, isTrue);
        expect(m.dtcCount, 2);
        expect(m.ignition, IgnitionType.spark);
        // Engine: evap (bit 2) incomplete. Transmission: catalyst incomplete.
        expect(
          [for (final x in m.monitors.where((x) => x.notReady)) x.monitor.key],
          ['catalyst', 'evap_system'],
        );
        expect(m.stateOf(ReadinessMonitor.o2Sensor)!.complete, isTrue);
      },
    );
  });

  group('Freeze frame (mode 02, frame 0)', () {
    // Frame stored for P0171, holding RPM, speed and voltage.
    Map<String, List<String?>> frame({
      List<String?>? list,
      Map<String, List<String?>> values = const {},
    }) => {
      '020200': [
        canReply([0x42, 0x02, 0x00, 0x01, 0x71]),
      ],
      '020000':
          list ??
          [
            canReply([
              0x42,
              0x00,
              0x00,
              ...bitmap(0x00, {0x02, 0x0C, 0x0D, 0x20}),
            ]),
          ],
      '020C00': [
        canReply([0x42, 0x0C, 0x00, 0x21, 0x70]),
      ],
      '020D00': [
        canReply([0x42, 0x0D, 0x00, 0x3E]),
      ],
      '024200': [
        canReply([0x42, 0x42, 0x00, 0x37, 0x78]),
      ],
      ...values,
    };

    test('reads only what the frame holds', () async {
      final (t, s) = await session(frame());
      final f = (await s.readFreezeFrame())!;
      expect(f.triggerCode, 'P0171');
      expect(f.ecu, contains('7E8'));
      expect(f.values, {0x0C: 2140, 0x0D: 62, 0x42: 14.2});
      expect(f.valueByKey('rpm'), 2140);
      expect(f.value(Pids.coolantTemp), isNull, reason: 'absent, not zero');
      // PIDs 01–20 outside the list are skipped; 42 is beyond it, so tried.
      expect(t.written, isNot(contains('020500')));
      expect(t.written, contains('024200'));
    });

    test('an unreadable list: every parameter is tried', () async {
      final (t, s) = await session(
        frame(
          list: [_noData],
          values: {
            for (final pid in Elm327Session.freezeFramePids)
              if (![0x0C, 0x0D, 0x42].contains(pid))
                '02${Pids.hex(pid)}00': [_noData],
          },
        ),
      );
      final f = (await s.readFreezeFrame())!;
      expect(f.values.keys.toSet(), {0x0C, 0x0D, 0x42});
      for (final pid in Elm327Session.freezeFramePids) {
        expect(t.written, contains('02${Pids.hex(pid)}00'));
      }
    });

    test('no frame stored (0000) → null, nothing more asked', () async {
      final (t, s) = await session({
        '020200': [
          canReply([0x42, 0x02, 0x00, 0x00, 0x00]),
        ],
      });
      expect(await s.readFreezeFrame(), isNull);
      expect(t.written.where((c) => c.startsWith('02')), ['020200']);
    });

    test('mode 02 not supported → null', () async {
      final (_, s) = await session({
        '020200': [_noData],
      });
      expect(await s.readFreezeFrame(), isNull);
      final (_, rejected) = await session({
        '020200': [
          canReply([0x7F, 0x02, 0x12]),
        ],
      });
      expect(await rejected.readFreezeFrame(), isNull);
    });

    test('a scanner that goes quiet part-way keeps what was read', () async {
      final (t, s) = await session(
        frame(
          values: {
            '020D00': [null],
          },
        ),
      );
      final f = (await s.readFreezeFrame())!;
      expect(f.values, {0x0C: 2140});
      expect(t.written, isNot(contains('024200')));
    });

    test('a silent first request is an error, not "no frame"', () async {
      final (_, s) = await session({});
      await expectLater(s.readFreezeFrame(), throwsA(isA<ObdException>()));
    });

    test('the module that stored the frame is preferred', () async {
      final (_, s) = await session({
        '020200': [
          twoModules(
            [0x42, 0x02, 0x00, 0x00, 0x00],
            [0x42, 0x02, 0x00, 0x07, 0x15],
          ),
        ],
        '020000': [_noData],
        '020D00': [
          twoModules([0x42, 0x0D, 0x00, 0x10], [0x42, 0x0D, 0x00, 0x30]),
        ],
        for (final pid in Elm327Session.freezeFramePids)
          if (pid != 0x0D) '02${Pids.hex(pid)}00': [_noData],
      });
      final f = (await s.readFreezeFrame())!;
      expect(f.triggerCode, 'P0715');
      expect(f.ecu, contains('7E9'));
      expect(f.value(Pids.speed), 0x30);
    });
  });
}
