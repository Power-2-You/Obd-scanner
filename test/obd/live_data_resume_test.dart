import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/obd/derived_metrics.dart';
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

/// A scripted scanner that can stop answering altogether, and start again.
class _Quiet extends ScriptedElm {
  _Quiet(super.script);

  bool silent = false;

  @override
  Future<void> write(Uint8List data) async {
    if (!silent) return super.write(data);
    written.add(latin1.decode(data).trim());
  }
}

/// A petrol car with no fuel-rate PID: the dashboard six, actual torque,
/// and three facts read once per connection – fuel type (petrol), OBD
/// standard and reference torque (250 Nm).
Map<String, List<String?>> _car() => {
  ...handshake(),
  '010C': [
    canReply([0x41, 0x0C, 0x0B, 0xB8]), // 750 rpm
  ],
  '010D': [
    canReply([0x41, 0x0D, 0x00]),
  ],
  '0105': [
    canReply([0x41, 0x05, 0x7D]),
  ],
  '0142': [
    canReply([0x41, 0x42, 0x37, 0x78]),
  ],
  '0104': [
    canReply([0x41, 0x04, 0x3F]),
  ],
  '0111': [
    canReply([0x41, 0x11, 0x25]),
  ],
  '0162': [
    canReply([0x41, 0x62, 155]), // 30 %
  ],
  '0151': [
    canReply([0x41, 0x51, 0x01]), // petrol
  ],
  '011C': [
    canReply([0x41, 0x1C, 0x07]),
  ],
  '0163': [
    canReply([0x41, 0x63, 0x00, 0xFA]), // 250 Nm
  ],
  '0101': ['7E80641010007650000\r\r>'],
  'ATRV': ['12.4V\r\r>'],
};

void main() {
  late _Quiet t;
  late LiveDataController live;

  setUp(() async {
    t = _Quiet(_car());
    final session = await readySession(t);
    session.supported = SupportedPids(
      {...Pids.dashboard, 0x01, 0x1C, 0x51, 0x62, 0x63},
      queriedRanges: {0x00, 0x20, 0x40, 0x60},
    );
    live = LiveDataController(
      connection: readyConnection(session),
      settings: SettingsRepository(MemoryDocumentStore())
        ..pollingIntervalMs = 5,
      log: DiagnosticLog(),
    );
  });

  tearDown(() {
    live.stop();
    live.dispose();
  });

  int asked(String cmd) => t.written.where((c) => c == cmd).length;

  double? torque() => DerivedMetrics.engineTorque(live.freshValueByKey).value;

  bool factsCurrent() =>
      live.fuelTypeCode == 1 &&
      live.freshValue(Pids.referenceTorque) == 250 &&
      live.freshValue(Pids.obdStandard) == 7;

  /// Polls until the facts are read, then lets the scanner go quiet until
  /// live data pauses.
  Future<void> pauseAfterFacts() async {
    live.start();
    await until(() => factsCurrent() && torque() != null);
    expect(torque(), 75);
    t.silent = true;
    await until(() => live.error != null);
    expect(live.polling, isFalse);
    // Paused, the facts are no longer confirmed: not shown as current.
    expect(live.fuelTypeCode, isNull);
    expect(live.freshValue(Pids.referenceTorque), isNull);
    expect(torque(), isNull);
    t.silent = false;
  }

  test('facts the scanner stopped confirming are read again when live data '
      'resumes', () async {
    await pauseAfterFacts();
    expect(asked('0163'), 1);

    live.start();
    await until(() => factsCurrent() && torque() != null);
    expect(asked('0151'), 2);
    expect(asked('011C'), 2);
    expect(asked('0163'), 2);
    expect(torque(), 75);
    expect(
      DerivedMetrics.enginePower(live.freshValueByKey).value,
      closeTo(75 * 750 / DerivedMetrics.powerConstant, 0.01),
    );

    // Read again once – not every cycle from then on.
    final cycles = live.cycles;
    await until(() => live.cycles >= cycles + 6);
    expect(asked('0163'), 2);
  });

  test('a one-off refresh reads them again too', () async {
    await pauseAfterFacts();
    await live.refreshOnce();
    expect(factsCurrent(), isTrue);
    expect(torque(), 75);
    expect(asked('0163'), 2);
    // Confirmed now: a second refresh leaves them alone.
    await live.refreshOnce();
    expect(asked('0163'), 2);
  });

  test('stopping and starting again does not re-read current facts', () async {
    live.start();
    await until(factsCurrent);
    live.stop();
    live.start();
    final cycles = live.cycles;
    await until(() => live.cycles >= cycles + 6);
    expect(asked('0151'), 1);
    expect(asked('0163'), 1);
  });
}
