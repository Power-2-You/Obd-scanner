import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';

import '../obd/test_support.dart';

// CAN 11-bit, headers on, spaces off: the dashboard's six readings.
const _rpm = '7E804410C0CE4000000\r\r>'; // 825 rpm
const _speed = '7E803410D0000000000\r\r>';
const _coolant = '7E80341057D00000000\r\r>';
const _voltage = '7E80441423723000000\r\r>';
const _load = '7E80341043F00000000\r\r>';
const _throttle = '7E80341112500000000\r\r>';

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('condition not met in ${ms}ms');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A real scanner whose reply to one voltage request, in the middle of the
/// starting dip, never arrives. Its channel waits the app's usual 3 s for
/// anything else.
class _Rig {
  _Rig._(this.session, this.connection, this.live);

  final Elm327Session session;
  final ConnectionController connection;
  final LiveDataController live;

  static Future<_Rig> start() async {
    final t = ScriptedElm({
      ...handshake(),
      '010C': [_rpm],
      '010D': [_speed],
      '0105': [_coolant],
      '0142': [_voltage],
      '0104': [_load],
      '0111': [_throttle],
      '0101': ['7E80641010007650000\r\r>'], // light off, no codes
      // Live data's first cycle, then the start: ignition on, the dip, one
      // lost reply, the engine running.
      'ATRV': [
        '12.6V\r\r>',
        '12.4V\r\r>',
        '10.3V\r\r>',
        null,
        '13.9V\r\r>',
        '14.1V\r\r>',
      ],
    });
    final s = await readySession(
      t,
      timeout: const Duration(seconds: 3),
      resync: const Duration(milliseconds: 20),
    );
    final c = readyConnection(s);
    final live = LiveDataController(
      connection: c,
      settings: SettingsRepository(MemoryDocumentStore())
        ..pollingIntervalMs = 2000,
      log: DiagnosticLog(),
    );
    live.start();
    await until(() => live.cycles > 0);
    return _Rig._(s, c, live);
  }

  BatteryTestController controller() =>
      BatteryTestController(connection: connection, live: live);

  void close() {
    live
      ..stop()
      ..dispose();
  }
}

void main() {
  test('starting step: a lost reply costs about half a second, not the '
      'scanner’s usual 3 s, and live data is still handed back', () async {
    final rig = await _Rig.start();
    addTearDown(rig.close);
    final t = rig.controller();
    addTearDown(t.dispose);
    expect(t.crankReplyTimeout, const Duration(milliseconds: 500));

    t.begin();
    expect(rig.live.polling, isFalse, reason: 'paused for the test');
    t.next(); // straight to starting
    expect(t.step, BatteryTestStep.cranking);
    await t.measure();

    expect(t.issue, isNull);
    final crank = t.crank!;
    expect(crank.dipSeen, isTrue);
    expect(crank.started, isTrue);
    expect(crank.lowest, 10.3);
    expect(crank.before, 12.4);

    // The gap the lost reply left in the trace.
    final dip = t.samples.firstWhere((s) => s.volts == 10.3);
    final after = t.samples.firstWhere((s) => s.at > dip.at);
    final gap = after.at - dip.at;
    expect(gap, greaterThanOrEqualTo(const Duration(milliseconds: 450)));
    expect(gap, lessThan(const Duration(milliseconds: 1500)));
    expect(
      rig.session.log.entries.any(
        (e) => e.message.contains('Timeout after 500 ms waiting for ATRV'),
      ),
      isTrue,
    );

    final r = await t.finish();
    expect(r!.crank, isNotNull);
    expect(rig.live.polling, isTrue, reason: 'live data handed back');
  });

  test('the other steps keep the channel’s usual patience', () async {
    final rig = await _Rig.start();
    addTearDown(rig.close);
    final t = rig.controller();
    addTearDown(t.dispose);
    t.begin();
    // Resting: 12.4 V, 10.3 V, then the reply that never comes.
    await t.measure();
    bool logged(String text) =>
        rig.session.log.entries.any((e) => e.message.contains(text));
    expect(logged('Timeout after 3000 ms waiting for ATRV'), isTrue);
    expect(logged('Timeout after 500 ms'), isFalse);
    t.cancel();
    expect(rig.live.polling, isTrue, reason: 'live data handed back');
  }, timeout: const Timeout(Duration(seconds: 30)));
}
