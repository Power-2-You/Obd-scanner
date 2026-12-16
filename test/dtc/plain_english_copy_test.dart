import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

/// Screens that promise plain English never show protocol jargon: not on a
/// fault's page, and not on the demo sheet App Review is sent to.
void main() {
  // Words a person shouldn't need to know to read the app.
  final jargon = RegExp(
    r'\b(mode \d|mode 0A|PID|protocol|bus|module|modules|CAN|frame format)\b',
    caseSensitive: false,
  );

  test('fault statuses say what they mean, without request numbers', () {
    for (final s in DtcStatus.values) {
      expect(s.description, isNot(matches(jargon)), reason: s.name);
      expect(s.description, isNot(endsWith('.')), reason: s.name);
    }
    expect(
      DtcStatus.stored.description,
      'The car confirmed this fault and stored it',
    );
    expect(
      DtcStatus.pending.description,
      'Seen once – the car is checking whether it comes back',
    );
    // As the Faults list explains them: never "can't be cleared by a scan
    // tool".
    expect(
      DtcStatus.permanent.description,
      'Stays until the car’s own self-tests show the fault is fixed – '
      'clearing codes doesn’t remove it',
    );
  });

  test('the demo scenarios are described in everyday words', () {
    for (final s in SimulationScenario.values) {
      expect(s.description, isNot(matches(jargon)), reason: s.name);
      expect(s.description.trim(), endsWith('.'), reason: s.name);
    }
    expect(
      SimulationScenario.ignitionOff.description,
      'The scanner is plugged in but the car is switched off.',
    );
    expect(
      SimulationScenario.multiModule.title,
      'Engine and gearbox computers',
    );
  });

  test('the guide shows bank 2’s fuel trims when the frame holds them', () {
    final now = DateTime(2026, 10, 27, 9);
    final facts = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.complete,
      scannedAt: now,
      stored: const [
        DiagnosticTroubleCode(code: 'P0174', status: DtcStatus.stored),
      ],
      milOn: true,
      reportedCount: 1,
      freezeFrame: FreezeFrame(
        triggerCode: 'P0174',
        values: const {
          Pids.rpm: 780,
          Pids.stftB1: 3.1,
          Pids.ltftB1: 4.7,
          Pids.stftB2: 12.5,
          Pids.ltftB2: 18.8,
        },
        readAt: now,
      ),
    );
    final a = MechanicGuide.answer(GuideQuestion.codes, facts);
    final frame = a.sections.firstWhere(
      (s) => s.title == 'When P0174 was stored',
    );
    final labels = [
      for (final i in frame.items)
        if (i is GuideFactItem) i.label,
    ];
    expect(
      labels,
      containsAllInOrder([
        'Short trim B1',
        'Long trim B1',
        'Short trim B2',
        'Long trim B2',
      ]),
    );
  });

  test('tile labels that were cut off at standard size are shorter', () {
    final throttle = MetricCatalog.forKey('commanded_throttle')!;
    expect(throttle.shortTitle, 'Throttle target');
    expect(MetricCatalog.forKey('trip_avg_economy')!.shortTitle, 'Avg fuel');
    expect(Pids.byKey('commanded_throttle')!.shortName, 'Throttle target');
  });
}
