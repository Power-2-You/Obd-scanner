import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

import 'discovery_and_freeze_frame_test.dart' show bitmap, session, twoModules;
import 'test_support.dart';

const _noData = 'NO DATA\r\r>';

/// Every freeze-frame request except [answered] gets NO DATA.
Map<String, List<String?>> _quietExcept(Iterable<String> answered) => {
  for (final pid in Elm327Session.freezeFramePids)
    if (!answered.contains('02${Pids.hex(pid)}00'))
      '02${Pids.hex(pid)}00': [_noData],
};

void main() {
  group('Bank 2 fuel trims', () {
    // "System too lean, bank 2": the frame holds both banks' trims.
    Map<String, List<String?>> leanBank2({required Set<int> holds}) => {
      '020200': [
        canReply([0x42, 0x02, 0x00, 0x01, 0x74]), // P0174
      ],
      '020000': [
        canReply([0x42, 0x00, 0x00, ...bitmap(0x00, holds)]),
      ],
      '020400': [
        canReply([0x42, 0x04, 0x00, 0x69]),
      ],
      '020600': [
        canReply([0x42, 0x06, 0x00, 0x82]), // +1.6 %
      ],
      '020700': [
        canReply([0x42, 0x07, 0x00, 0x83]), // +2.3 %
      ],
      '020800': [
        canReply([0x42, 0x08, 0x00, 0x9A]), // +20.3 %
      ],
      '020900': [
        canReply([0x42, 0x09, 0x00, 0xA0]), // +25.0 %
      ],
      '020C00': [
        canReply([0x42, 0x0C, 0x00, 0x0B, 0xB8]), // 750 rpm
      ],
      '024200': [_noData],
    };

    test('are read when the frame holds them', () async {
      final (t, s) = await session(
        leanBank2(holds: {0x02, 0x04, 0x06, 0x07, 0x08, 0x09, 0x0C}),
      );
      final f = (await s.readFreezeFrame())!;
      expect(f.triggerCode, 'P0174');
      expect(f.value(Pids.stftB2), closeTo(20.3, 0.05));
      expect(f.value(Pids.ltftB2), 25);
      expect(f.value(Pids.stftB1), closeTo(1.6, 0.05));
      expect(f.value(Pids.ltftB1), closeTo(2.3, 0.05));
      expect(f.value(Pids.rpm), 750);
      expect(t.written, containsAllInOrder(['020700', '020800', '020900']));
    });

    test('are not asked of a one-bank engine whose frame lacks them', () async {
      final (t, s) = await session(
        leanBank2(holds: {0x02, 0x04, 0x06, 0x07, 0x0C}),
      );
      final f = (await s.readFreezeFrame())!;
      expect(f.values.keys, isNot(contains(Pids.stftB2)));
      expect(t.written, isNot(contains('020800')));
      expect(t.written, isNot(contains('020900')));
    });

    test('come right after bank 1 in the frame order', () {
      const order = Elm327Session.freezeFramePids;
      expect(order.indexOf(Pids.stftB2), order.indexOf(Pids.ltftB1) + 1);
      expect(order.indexOf(Pids.ltftB2), order.indexOf(Pids.stftB2) + 1);
    });
  });

  group('Only the module that stored the frame', () {
    // The engine (7E8) stored P0301; the transmission (7E9) keeps its own
    // frame, for P0715.
    final trigger = twoModules(
      [0x42, 0x02, 0x00, 0x03, 0x01],
      [0x42, 0x02, 0x00, 0x07, 0x15],
    );
    final engineRpm = canReply([0x42, 0x0C, 0x00, 0x21, 0x70]); // 2140 rpm

    test('a value only another module gives is left out', () async {
      final (_, s) = await session({
        '020200': [trigger],
        '020000': [
          twoModules(
            [
              0x42,
              0x00,
              0x00,
              ...bitmap(0x00, {0x02, 0x0C}),
            ],
            [
              0x42,
              0x00,
              0x00,
              ...bitmap(0x00, {0x02, 0x05, 0x0D}),
            ],
          ),
        ],
        '020C00': [engineRpm],
        // Only the transmission answers: its 12.0 V is not the engine's.
        '024200': [
          canReply([0x42, 0x42, 0x00, 0x2E, 0xE0], header: 0x7E9),
        ],
      });
      final f = (await s.readFreezeFrame())!;
      expect(f.triggerCode, 'P0301');
      expect(f.ecu, contains('7E8'));
      expect(f.values, {Pids.rpm: 2140});
    });

    test('another module\'s parameter list is no guide: everything is '
        'tried, and only the engine\'s answers count', () async {
      final (t, s) = await session({
        '020200': [trigger],
        // Only the transmission says what its frame holds.
        '020000': [
          canReply([
            0x42,
            0x00,
            0x00,
            ...bitmap(0x00, {0x02, 0x05}),
          ], header: 0x7E9),
        ],
        // The transmission's coolant reading (40 °C) is not the engine's.
        '020500': [
          canReply([0x42, 0x05, 0x00, 0x50], header: 0x7E9),
        ],
        '020C00': [engineRpm],
        ..._quietExcept(['020500', '020C00']),
      });
      final f = (await s.readFreezeFrame())!;
      expect(f.values, {Pids.rpm: 2140});
      for (final pid in Elm327Session.freezeFramePids) {
        expect(t.written, contains('02${Pids.hex(pid)}00'));
      }
    });

    test('when both answer, the engine\'s value is the one kept', () async {
      final (_, s) = await session({
        '020200': [trigger],
        '020000': [_noData],
        '020D00': [
          twoModules([0x42, 0x0D, 0x00, 0x3E], [0x42, 0x0D, 0x00, 0x10]),
        ],
        ..._quietExcept(['020D00']),
      });
      final f = (await s.readFreezeFrame())!;
      expect(f.values, {Pids.speed: 62});
    });
  });
}
