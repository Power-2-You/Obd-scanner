import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/cleared_history.dart';
import 'package:my_garage_hero_iq/dtc/freeze_frame.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

void main() {
  group('FreezeFrame', () {
    final frame = FreezeFrame(
      triggerCode: 'P0301',
      values: const {Pids.rpm: 2140, Pids.coolantTemp: 88, Pids.stftB1: 4.6875},
      readAt: DateTime(2026, 1, 1, 9),
      ecu: 'ECU 7E8 (usually engine)',
    );

    test('values by PID and by key; missing ones are null', () {
      expect(frame.value(Pids.rpm), 2140);
      expect(frame.valueByKey('coolant_temp'), 88);
      expect(frame.valueByKey('speed'), isNull);
      expect(frame.valueByKey('not_a_key'), isNull);
      expect(frame.isEmpty, isFalse);
    });

    test('json uses readable keys and round-trips', () {
      final json = frame.toJson();
      expect(json['values'], {
        'rpm': 2140,
        'coolant_temp': 88,
        'stft_b1': 4.6875,
      });
      final back = FreezeFrame.fromJson(json);
      expect(back.triggerCode, 'P0301');
      expect(back.values, frame.values);
      expect(back.readAt, frame.readAt);
      expect(back.ecu, frame.ecu);
    });

    test('unknown keys are dropped, not guessed', () {
      final back = FreezeFrame.fromJson({
        'triggerCode': 'P0171',
        'values': {'rpm': 800, 'warp_drive': 9, 'speed': 'fast'},
        'readAt': '2026-01-01T09:00:00.000',
      });
      expect(back.values, {Pids.rpm: 800});
      expect(back.ecu, isNull);
    });
  });

  group('ClearedHistory', () {
    test('json round trip keeps unknowns as null', () {
      const h = ClearedHistory(warmUps: 41, distanceKm: 1204, minutes: 1860);
      final back = ClearedHistory.fromJson(h.toJson());
      expect(back.warmUps, 41);
      expect(back.distanceKm, 1204);
      expect(back.minutes, 1860);
      expect(back.milDistanceKm, isNull);
      expect(back.milMinutes, isNull);
      expect(back.isEmpty, isFalse);
      expect(const ClearedHistory().isEmpty, isTrue);
    });
  });
}
