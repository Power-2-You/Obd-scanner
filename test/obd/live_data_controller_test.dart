import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';

import '../transport/connection_harness.dart';
import 'test_support.dart';

// CAN 11-bit, headers on, spaces off. Speed (010D) is 50 km/h.
const _rpm = '7E804410C1AF8000000\r\r>';
const _speed = '7E803410D3200000000\r\r>';
const _coolant = '7E80341054E00000000\r\r>';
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

LiveDataController liveOn(
  ConnectionController c, {
  DateTime Function()? clock,
}) {
  final settings = SettingsRepository(MemoryDocumentStore())
    ..pollingIntervalMs = 5;
  return LiveDataController(
    connection: c,
    settings: settings,
    log: DiagnosticLog(),
    clock: clock,
  );
}

void main() {
  group('A reading whose refresh fails is not shown as live', () {
    late ScriptedElm transport;
    late LiveDataController live;

    setUp(() async {
      transport = ScriptedElm({
        ...handshake(),
        '010C': [_rpm],
        // Speed answers once, then the scanner stops answering it.
        '010D': [_speed, null],
        '0105': [_coolant],
        '0142': [_voltage],
        '0104': [_load],
        '0111': [_throttle],
        '0101': ['7E80641018307650000\r\r>'],
        'ATRV': ['12.4V\r\r>'],
      });
      final session = await readySession(
        transport,
        timeout: const Duration(milliseconds: 30),
        resync: const Duration(milliseconds: 10),
      );
      live = liveOn(readyConnection(session));
    });

    tearDown(() {
      live.stop();
      live.dispose();
    });

    // Superseded expectation: a failed parameter used to abort the whole
    // cycle (and "lastUpdate" with it). Now only that reading is marked
    // stale and counted; the other values keep updating, so the scanner is
    // still answering and "lastUpdate" moves on.
    test(
      'only the failed reading goes stale; the rest keep updating',
      () async {
        live.start();
        await until(() => live.lastUpdate != null);
        final speed = live.readings[Pids.speed]!;
        expect(speed.hasValue, isTrue);
        expect(live.freshValue(Pids.speed), 50);
        final goodUpdate = live.lastUpdate!;
        final goodCycles = live.cycles;

        // The next cycle's speed request gets no answer.
        await until(() => live.readings[Pids.speed]!.isStale);
        await until(() => live.cycles >= goodCycles + 3);
        final stale = live.readings[Pids.speed]!;
        expect(live.polling, isTrue);
        expect(live.error, isNull);
        expect(stale.isStale, isTrue);
        expect(stale.hasValue, isFalse, reason: 'old number is not a value');
        expect(stale.time, speed.time, reason: 'its own time is the last good');
        expect(live.freshValue(Pids.speed), isNull);
        expect(live.isStale(Pids.speed), isTrue);
        expect(live.freshValue(Pids.rpm), 1726);
        expect(live.lastUpdate!.isBefore(goodUpdate), isFalse);
        expect(live.failureCounts[Pids.speed], greaterThanOrEqualTo(1));
      },
    );

    test('a parameter that keeps failing is not asked every cycle', () async {
      live.start();
      await until(() => live.cycles >= 20, ms: 8000);
      live.stop();
      final rpmAsked = transport.written.where((c) => c == '010C').length;
      final speedAsked = transport.written.where((c) => c == '010D').length;
      expect(rpmAsked, greaterThanOrEqualTo(20));
      // Answered once, missed twice (each with one retry), then backed off.
      expect(speedAsked, lessThan(rpmAsked ~/ 2));
    });
  });

  group('When the scanner stops answering altogether', () {
    // Superseded expectation: polling used to pause when one parameter
    // failed three cycles running. It now pauses when three requests in a
    // row go unanswered – the scanner itself has gone quiet.
    test(
      'after repeated failures every reading is stale and polling pauses',
      () async {
        final transport = ScriptedElm({
          ...handshake(),
          '010C': [_rpm, null],
          '010D': [_speed, null],
          '0105': [_coolant, null],
          '0142': [_voltage, null],
          '0104': [_load, null],
          '0111': [_throttle, null],
          '0101': ['7E80641018307650000\r\r>', null],
          'ATRV': ['12.4V\r\r>', null],
        });
        final session = await readySession(
          transport,
          timeout: const Duration(milliseconds: 30),
          resync: const Duration(milliseconds: 10),
        );
        final live = liveOn(readyConnection(session));
        live.start();
        await until(() => live.error != null);
        expect(live.polling, isFalse);
        expect(live.error, contains('stopped answering'));
        for (final r in live.readings.values) {
          expect(r.hasValue, isFalse, reason: 'pid ${r.pid}');
        }
        expect(live.isUpdating, isFalse);
        live.dispose();
      },
    );
  });

  group('Readings age out', () {
    test('older than maxReadingAge is not fresh; fresh ones are', () async {
      var now = DateTime(2026, 1, 1, 9);
      final session = await readySession(ScriptedElm(handshake()));
      final live = liveOn(readyConnection(session), clock: () => now);
      live.readings[Pids.rpm] = PidReading(
        pid: Pids.rpm,
        status: ReadingStatus.live,
        time: now,
        value: 820,
      );
      expect(live.freshValue(Pids.rpm), 820);
      now = now.add(const Duration(seconds: 9));
      expect(live.freshValue(Pids.rpm), 820);
      now = now.add(const Duration(seconds: 2)); // 11 s old
      expect(live.freshValue(Pids.rpm), isNull);
      expect(live.isStale(Pids.rpm), isTrue);
      // The raw reading is untouched; only its freshness changed.
      expect(live.readings[Pids.rpm]!.hasValue, isTrue);
      live.dispose();
    });

    test('isUpdating reflects how recently the scanner answered', () async {
      var now = DateTime(2026, 1, 1, 9);
      final session = await readySession(ScriptedElm(handshake()));
      final live = liveOn(readyConnection(session), clock: () => now);
      expect(live.isUpdating, isFalse);
      live
        ..polling = true
        ..lastUpdate = now;
      expect(live.isUpdating, isTrue);
      now = now.add(const Duration(seconds: 12));
      expect(live.isUpdating, isFalse);
      live.polling = false;
      live.dispose();
    });
  });

  group('A leftover error does not outlive the connection that caused it', () {
    test('error is cleared when the next connection starts', () async {
      final h = ConnectionHarness();
      await h.controller.connectBle(h.device);
      final live = LiveDataController(
        connection: h.controller,
        settings: h.settings,
        log: h.log,
      );
      live.error = 'Live data paused: the scanner stopped answering.';

      await h.gateway.disconnect(ConnectionHarness.deviceId); // link drops
      await until(() => h.controller.phase == ConnectionPhase.failed);
      // Still reported while the link is down…
      expect(live.error, isNotNull);

      // …but a fresh connection starts clean, so the dashboard's
      // `live.error == null` auto-start check passes again.
      await h.controller.connectBle(h.device);
      expect(h.controller.isReady, isTrue);
      expect(live.error, isNull);
      live.dispose();
    });

    test('readings are marked stale when the link is lost', () async {
      final h = ConnectionHarness();
      await h.controller.connectBle(h.device);
      final live = LiveDataController(
        connection: h.controller,
        settings: h.settings,
        log: h.log,
      );
      live.readings[Pids.rpm] = PidReading(
        pid: Pids.rpm,
        status: ReadingStatus.live,
        time: DateTime.now(),
        value: 820,
      );
      await h.gateway.disconnect(ConnectionHarness.deviceId);
      await until(() => h.controller.phase == ConnectionPhase.failed);
      expect(live.readings[Pids.rpm]!.hasValue, isFalse);
      expect(live.freshValue(Pids.rpm), isNull);
      live.dispose();
    });
  });

  group('Every supported parameter is polled, by tier', () {
    // Dashboard six, plus intake air and oil temperature (normal), fuel
    // level (slow) and the OBD standard (once).
    Future<(ScriptedElm, LiveDataController)> rig({
      List<String?> obdStandard = const [],
    }) async {
      final t = ScriptedElm({
        ...handshake(),
        '010C': [_rpm],
        '010D': [_speed],
        '0105': [_coolant],
        '0142': [_voltage],
        '0104': [_load],
        '0111': [_throttle],
        '010F': [
          canReply([0x41, 0x0F, 0x44]),
        ],
        '015C': [
          canReply([0x41, 0x5C, 0x82]),
        ],
        '012F': [
          canReply([0x41, 0x2F, 0xA0]),
        ],
        '011C': obdStandard.isEmpty
            ? [
                canReply([0x41, 0x1C, 0x07]),
              ]
            : obdStandard,
        '0101': ['7E80641010007650000\r\r>'],
        'ATRV': ['12.4V\r\r>'],
      });
      final session = await readySession(t);
      session.supported = SupportedPids(
        {...Pids.dashboard, 0x01, 0x0F, 0x5C, 0x2F, 0x1C},
        queriedRanges: {0x00, 0x20, 0x40},
      );
      return (t, liveOn(readyConnection(session)));
    }

    int asked(ScriptedElm t, String cmd) =>
        t.written.where((c) => c == cmd).length;

    test('realtime every cycle, normal every 3rd, slow every 15th, '
        'once once', () async {
      final (t, live) = await rig();
      live.start();
      await until(() => live.cycles >= 30, ms: 8000);
      live.stop();
      expect(asked(t, '010C'), greaterThanOrEqualTo(30));
      expect(asked(t, '010F'), inInclusiveRange(9, 12));
      expect(asked(t, '015C'), inInclusiveRange(9, 12));
      expect(asked(t, '012F'), inInclusiveRange(2, 4));
      expect(asked(t, '011C'), 1);
      expect(live.readings[Pids.obdStandard]!.text, 'EOBD and OBD-II');
      expect(live.freshValue(Pids.oilTemp), 90);
      live.dispose();
    });

    test('a once-per-connection read that failed is tried once more', () async {
      final (t, live) = await rig(obdStandard: ['NO DATA\r\r>']);
      live.start();
      await until(() => live.cycles >= 12, ms: 8000);
      live.stop();
      expect(asked(t, '011C'), 2);
      expect(live.freshValue(Pids.obdStandard), isNull);
      expect(live.failureCounts[Pids.obdStandard], 2);
      live.dispose();
    });

    test('activePids: what the vehicle supports, plus the dashboard', () async {
      final (_, live) = await rig();
      expect(live.activePids, [
        ...Pids.dashboard,
        Pids.intakeAirTemp,
        Pids.fuelLevel,
        Pids.oilTemp,
        Pids.obdStandard,
      ]);
      live.dispose();
    });

    test('refreshOnce reads every active parameter once', () async {
      final (t, live) = await rig();
      await live.refreshOnce();
      for (final cmd in [
        '010C', '010D', '0105', '0142', '0104', '0111', '010F', '015C', //
        '012F', '011C', '0101', 'ATRV',
      ]) {
        expect(asked(t, cmd), 1, reason: cmd);
      }
      expect(live.lastUpdate, isNotNull);
      expect(live.freshMonitorStatus!.allReady, isTrue);
      // Facts already read this connection are not asked again.
      await live.refreshOnce();
      expect(asked(t, '011C'), 1);
      expect(asked(t, '010C'), 2);
      live.dispose();
    });
  });

  group('Freshness depends on how often a parameter is read', () {
    Future<(LiveDataController, SettingsRepository)> rig(
      DateTime Function() clock,
    ) async {
      final session = await readySession(ScriptedElm(handshake()));
      final settings = SettingsRepository(MemoryDocumentStore())
        ..pollingIntervalMs = 1000;
      final live = LiveDataController(
        connection: readyConnection(session),
        settings: settings,
        log: DiagnosticLog(),
        clock: clock,
      );
      return (live, settings);
    }

    PidReading reading(int pid, DateTime time, double value) => PidReading(
      pid: pid,
      status: ReadingStatus.live,
      time: time,
      value: value,
    );

    test('maxAgeFor scales with the tier and the update rate', () async {
      final (live, settings) = await rig(DateTime.now);
      const s = Duration(seconds: 1);
      expect(live.maxAgeFor(Pids.rpm), s * 10);
      expect(live.maxAgeFor(Pids.oilTemp), s * 10, reason: 'never below');
      expect(live.maxAgeFor(Pids.fuelLevel), s * 37.5);
      expect(
        live.maxAgeFor(Pids.fuelType),
        LiveDataController.connectionLifetime,
      );
      settings.pollingIntervalMs = 5000;
      expect(live.maxAgeFor(Pids.rpm), s * 10);
      expect(live.maxAgeFor(Pids.oilTemp), s * 37.5);
      expect(live.maxAgeFor(Pids.fuelLevel), s * 187.5);
      expect(live.cyclePeriod, s * 5);
      live.dispose();
    });

    test('a slow value stays fresh longer than a realtime one', () async {
      var now = DateTime(2026, 1, 1, 9);
      final (live, _) = await rig(() => now);
      live.readings[Pids.rpm] = reading(Pids.rpm, now, 820);
      live.readings[Pids.fuelLevel] = reading(Pids.fuelLevel, now, 63);
      now = now.add(const Duration(seconds: 30));
      expect(live.freshValue(Pids.rpm), isNull);
      expect(live.isStale(Pids.rpm), isTrue);
      expect(live.freshValue(Pids.fuelLevel), 63);
      expect(live.freshValueByKey('fuel_level'), 63);
      now = now.add(const Duration(seconds: 10)); // 40 s old
      expect(live.freshValue(Pids.fuelLevel), isNull);
      expect(live.isStale(Pids.fuelLevel), isTrue);
      expect(live.readingByKey('fuel_level')!.value, 63);
      expect(live.freshValueByKey('no_such_key'), isNull);
      live.dispose();
    });

    test('facts read once stay fresh for the whole connection', () async {
      var now = DateTime(2026, 1, 1, 9);
      final (live, _) = await rig(() => now);
      live.readings[Pids.fuelType] = reading(Pids.fuelType, now, 1);
      now = now.add(const Duration(hours: 3));
      expect(live.freshValue(Pids.fuelType), 1);
      // A dropped link still makes it unconfirmed.
      live.readings[Pids.fuelType] = live.readings[Pids.fuelType]!.asStale();
      expect(live.freshValue(Pids.fuelType), isNull);
      live.dispose();
    });
  });

  group('Statistics and chart series', () {
    late LiveDataController live;
    final t0 = DateTime(2026, 1, 1, 9);

    setUp(() async {
      final session = await readySession(ScriptedElm(handshake()));
      live = liveOn(readyConnection(session));
    });
    tearDown(() => live.dispose());

    PidReading at(int pid, Duration offset, double value) => PidReading(
      pid: pid,
      status: ReadingStatus.live,
      time: t0.add(offset),
      value: value,
    );

    test('min, max, mean and count since connection', () {
      for (final (i, v) in [(0, 800.0), (1, 1200.0), (2, 1000.0)]) {
        live.debugIngest(at(Pids.rpm, Duration(seconds: i), v));
      }
      // Gaps are not values.
      live.debugIngest(
        PidReading(pid: Pids.rpm, status: ReadingStatus.noData, time: t0),
      );
      live.debugIngest(
        at(Pids.rpm, const Duration(seconds: 3), 1400).asStale(),
      );
      final s = live.stats[Pids.rpm]!;
      expect((s.min, s.max, s.mean, s.count), (800.0, 1200.0, 1000.0, 3));
      expect(live.readings[Pids.rpm]!.isStale, isTrue);
      expect(live.history[Pids.rpm], [800, 1200, 1000]);
      final series = live.series[Pids.rpm]!;
      expect(series.map((p) => p.value), [800, 1200, 1000]);
      expect(series.last.time, t0.add(const Duration(seconds: 2)));
    });

    test('status codes are kept as readings but not charted', () {
      live.debugIngest(
        PidReading(
          pid: Pids.fuelSystemStatus,
          status: ReadingStatus.live,
          time: t0,
          value: 2,
          text: 'Closed loop (using oxygen sensor)',
        ),
      );
      expect(live.readings[Pids.fuelSystemStatus]!.text, contains('Closed'));
      expect(live.stats[Pids.fuelSystemStatus], isNull);
      expect(live.series[Pids.fuelSystemStatus], isNull);
      expect(live.history[Pids.fuelSystemStatus], isNull);
    });

    test('series keeps at most 600 samples', () {
      for (var i = 0; i < 650; i++) {
        live.debugIngest(
          at(Pids.speed, Duration(milliseconds: 500 * i), i.toDouble()),
        );
      }
      final series = live.series[Pids.speed]!;
      expect(series, hasLength(LiveDataController.seriesCapacity));
      expect(series.first.value, 50);
      expect(live.stats[Pids.speed]!.count, 650);
      expect(live.history[Pids.speed], hasLength(60));
    });

    test('series reaches back ten minutes', () {
      for (var i = 0; i < 400; i++) {
        live.debugIngest(
          at(Pids.coolantTemp, Duration(seconds: 2 * i), 80 + i % 5),
        );
      }
      final series = live.series[Pids.coolantTemp]!;
      expect(series, hasLength(301));
      expect(series.first.time, t0.add(const Duration(seconds: 198)));
    });
  });

  group('Whether the vehicle reports a parameter', () {
    test('supported, unsupported or unknown', () async {
      final session = await readySession(ScriptedElm(handshake()));
      session.supported = SupportedPids({0x0C}, queriedRanges: {0x00});
      final live = liveOn(readyConnection(session));
      expect(live.supportOf(Pids.rpm), SupportState.supported);
      expect(live.supportOf(Pids.speed), SupportState.unsupported);
      expect(live.supportOf(Pids.fuelRate), SupportState.unknown);
      // A module that rejects the request does not have it either.
      live.readings[Pids.rpm] = PidReading(
        pid: Pids.rpm,
        status: ReadingStatus.unsupported,
        time: DateTime.now(),
      );
      expect(live.supportOf(Pids.rpm), SupportState.unsupported);
      live.dispose();
    });

    test('unknown while not connected', () {
      final h = ConnectionHarness();
      final live = LiveDataController(
        connection: h.controller,
        settings: h.settings,
        log: h.log,
      );
      expect(live.supportOf(Pids.rpm), SupportState.unknown);
      live.dispose();
    });
  });

  test('a new connection starts with empty statistics and charts', () async {
    final h = ConnectionHarness();
    await h.controller.connectBle(h.device);
    final live = LiveDataController(
      connection: h.controller,
      settings: h.settings,
      log: h.log,
    );
    live.debugIngest(
      PidReading(
        pid: Pids.rpm,
        status: ReadingStatus.live,
        time: DateTime.now(),
        value: 820,
      ),
    );
    live.failureCounts[Pids.speed] = 2;
    live.cycles = 7;
    expect(live.stats, isNotEmpty);

    await h.controller.connectBle(h.device);
    expect(h.controller.transport!.state, LinkState.connected);
    expect(live.readings, isEmpty);
    expect(live.history, isEmpty);
    expect(live.stats, isEmpty);
    expect(live.series, isEmpty);
    expect(live.failureCounts, isEmpty);
    expect(live.cycles, 0);
    live.dispose();
  });
}
