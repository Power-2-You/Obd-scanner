import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'test_support.dart';

Future<void> until(bool Function() ok, {int ms = 4000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('condition not met in ${ms}ms');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A scripted scanner on which every request takes [perRequest] of the
/// test's clock, like a real Bluetooth link (50–150 ms a request).
class _Paced extends ScriptedElm {
  _Paced(super.script, {required this.perRequest});

  final Duration perRequest;
  DateTime now = DateTime(2026, 1, 1, 9);

  /// Called with each command as it is written.
  void Function(String command)? onWrite;

  @override
  Future<void> write(Uint8List data) async {
    now = now.add(perRequest);
    onWrite?.call(latin1.decode(data).trim());
    // A real link answers from the event loop, not a microtask: without
    // this a cycle that never waits would starve the test's own timers.
    await Future<void>.delayed(Duration.zero);
    return super.write(data);
  }
}

/// Every normal-tier parameter: with the dashboard six, about twenty
/// requests a cycle.
final _normal = [
  for (final pid in Pids.allLive)
    if (Pids.all[pid]!.tier == PidTier.normal) '01${Pids.hex(pid)}',
];

Future<(_Paced, LiveDataController)> _rig({
  required int intervalMs,
  required Duration perRequest,
  Map<String, List<String?>> overrides = const {},
}) async {
  final pids = [
    ...Pids.dashboard,
    for (final pid in Pids.allLive)
      if (Pids.all[pid]!.tier == PidTier.normal) pid,
  ];
  final t = _Paced({
    ...handshake(),
    for (final pid in pids)
      '01${Pids.hex(pid)}': [
        canReply([0x41, pid, ...List.filled(Pids.all[pid]!.dataBytes, 0x40)]),
      ],
    '0101': ['7E80641010007650000\r\r>'],
    'ATRV': ['12.4V\r\r>'],
    ...overrides,
  }, perRequest: perRequest);
  final session = await readySession(t);
  session.supported = SupportedPids({
    ...pids,
    0x01,
  }, queriedRanges: SupportedPids.rangeBases.toSet());
  final live = LiveDataController(
    connection: readyConnection(session),
    settings: SettingsRepository(MemoryDocumentStore())
      ..pollingIntervalMs = intervalMs,
    log: DiagnosticLog(),
    clock: () => t.now,
  );
  return (t, live);
}

/// Requests written from [start] on.
List<String> _since(ScriptedElm t, int start) => t.written.sublist(start);

/// Whether the engine-speed request at [i] reads the dials again, rather
/// than opening a cycle (which goes on to coolant temperature).
bool _isReread(List<String> polled, int i) =>
    polled[i] == '010C' &&
    i + 2 < polled.length &&
    _normal.contains(polled[i + 2]);

void main() {
  test('on a cycle longer than the chosen interval, the dials are read again '
      'between the slower parameters', () async {
    // 100 ms a request and "every 1 s": a cycle takes about 2 s.
    final (t, live) = await _rig(
      intervalMs: 1000,
      perRequest: const Duration(milliseconds: 100),
    );
    addTearDown(live.dispose);
    final notified = <String>[];
    live.addListener(() => notified.add(t.written.last));
    final start = t.written.length;
    live.start();
    await until(() => live.cycles >= 6);
    live.stop();

    final polled = _since(t, start);
    final rpm = polled.where((c) => c == '010C').length;
    final speed = polled.where((c) => c == '010D').length;
    expect(rpm, greaterThanOrEqualTo(2 * live.cycles), reason: '$polled');
    expect((rpm - speed).abs(), lessThanOrEqualTo(1), reason: 'both dials');
    // About every 1 s (ten requests), not once per 2 s cycle.
    final at = [
      for (var i = 0; i < polled.length; i++)
        if (polled[i] == '010C') i,
    ];
    for (var i = 1; i < at.length; i++) {
      expect(at[i] - at[i - 1], lessThanOrEqualTo(12), reason: '$polled');
    }
    // Each extra reading reaches the gauges straight away.
    expect(notified, contains('010D'));
    // And the rate they really refresh at is known.
    expect(live.dialRefresh!.inMilliseconds, inInclusiveRange(750, 1200));
  });

  test('at least four slower parameters between two dial readings', () async {
    // "Every 0.5 s" on a slow link.
    final (t, live) = await _rig(
      intervalMs: 500,
      perRequest: const Duration(milliseconds: 150),
    );
    addTearDown(live.dispose);
    final start = t.written.length;
    live.start();
    await until(() => live.cycles >= 6);
    live.stop();
    final polled = _since(t, start);
    var rereads = 0;
    var slower = 0;
    for (var i = 0; i < polled.length; i++) {
      if (polled[i] == '010C') {
        if (_isReread(polled, i)) {
          rereads++;
          expect(slower, greaterThanOrEqualTo(4), reason: '$i in $polled');
        }
        slower = 0;
      } else if (_normal.contains(polled[i])) {
        slower++;
      }
    }
    expect(rereads, greaterThanOrEqualTo(live.cycles));
    // That link can't keep up with 0.5 s, and the rate reached says so.
    expect(live.dialRefresh!.inMilliseconds, greaterThan(750));
  });

  test(
    'a cycle that fits in the interval reads the dials once, as before',
    () async {
      // 10 ms a request: the whole cycle takes about 0.2 s of the 0.25 s.
      final (t, live) = await _rig(
        intervalMs: 250,
        perRequest: const Duration(milliseconds: 10),
      );
      addTearDown(live.dispose);
      final start = t.written.length;
      live.start();
      await until(() => live.cycles >= 4);
      live.stop();
      final rpm = _since(t, start).where((c) => c == '010C').length;
      expect(rpm, inInclusiveRange(live.cycles, live.cycles + 1));
    },
  );

  test('a dial that missed waits for the next cycle', () async {
    // Road speed misses its first request, then answers.
    final (t, live) = await _rig(
      intervalMs: 1000,
      perRequest: const Duration(milliseconds: 100),
      overrides: {
        '010D': [
          'NO DATA\r\r>',
          canReply([0x41, 0x0D, 0x40]),
        ],
      },
    );
    addTearDown(live.dispose);
    final byCycle = <(int, String)>[];
    t.onWrite = (c) => byCycle.add((live.cycles, c));
    live.start();
    await until(() => live.cycles >= 3);
    live.stop();
    int asked(int cycle, String c) =>
        byCycle.where((e) => e == (cycle, c)).length;
    expect(asked(0, '010C'), 2, reason: 'engine speed is read again');
    expect(asked(0, '010D'), 1, reason: 'road speed is not');
    expect(asked(1, '010D'), 2, reason: 'answering again, it is');
    expect(live.freshValue(Pids.speed), 64);
  });
}
