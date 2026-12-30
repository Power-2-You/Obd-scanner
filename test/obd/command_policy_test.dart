import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/commands/command_policy.dart';

void main() {
  test('allows the read-only command set', () {
    for (final c in [
      'ATZ',
      'ATE0',
      'ATL0',
      'ATS0',
      'ATH1',
      'ATSP0',
      'ATDPN',
      'ATRV',
      '0100',
      '010C',
      '0142',
      '01A0',
      '01A6',
      '03',
      '07',
      '0A',
      '0902',
    ]) {
      expect(CommandPolicy.isAllowed(c), isTrue, reason: c);
    }
  });

  test('clearing codes is blocked on the general path, in every form', () {
    expect(CommandPolicy.clearCodesCommand, '04');
    for (final c in [
      '04',
      '0 4',
      '0400',
      '04FFFF',
      '0404',
      '1404',
      '14FFFFFF',
    ]) {
      expect(CommandPolicy.isAllowed(c), isFalse, reason: c);
    }
  });

  test('blocks clearing codes, actuator control, UDS and adapter writes', () {
    for (final c in [
      '04', // clear DTCs
      '08', '0801', // actuator control
      '1003', '1101', '2701', '2EF190', '2F', '3101', '34', '36', '3B', // UDS
      'ATPP0CSV', 'ATSH7E0', 'ATMA', 'ATWS', 'ATD', 'STFAC', // adapter
      '0904', '010C0D', // outside allow-list
      '', 'ZZ',
    ]) {
      expect(CommandPolicy.isAllowed(c), isFalse, reason: c);
    }
  });

  test('freeze frames: one PID from frame 0 only', () {
    for (final c in ['020200', '020000', '020C00', '024200', '02 0C 00']) {
      expect(CommandPolicy.isAllowed(c), isTrue, reason: c);
    }
    for (final c in [
      '02', // no PID
      '0201', // no frame number
      '020C01', // frame 1
      '020CFF', // frame 255
      '020C0000', // too long
      '020C000D00', // several PIDs at once
      '020C0', // odd length
      '02GG00', // not hex
    ]) {
      expect(CommandPolicy.isAllowed(c), isFalse, reason: c);
    }
  });
}
