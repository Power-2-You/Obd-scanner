import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../history/report_rig.dart';

/// The guide says plainly what the Faults tab shows: a permanent code is a
/// fault the car hasn't confirmed fixed – never "no fault codes" – and a
/// counter at the top of its range is "or more", never an exact value.
void main() {
  final now = DateTime(2026, 10, 26, 14, 30);
  final scannedAt = DateTime(2026, 10, 26, 14, 25);

  DiagnosticTroubleCode code(String c, [DtcStatus s = DtcStatus.stored]) =>
      DiagnosticTroubleCode(code: c, status: s);

  MonitorStatus readiness({
    bool milOn = false,
    int dtcCount = 0,
    bool catalystReady = true,
  }) => MonitorStatus(
    milOn: milOn,
    dtcCount: dtcCount,
    monitors: [
      for (final m in [
        ReadinessMonitor.misfire,
        ReadinessMonitor.fuelSystem,
        ReadinessMonitor.components,
        ReadinessMonitor.catalyst,
      ])
        MonitorState(
          monitor: m,
          available: true,
          complete: catalystReady || m != ReadinessMonitor.catalyst,
        ),
    ],
  );

  GuideAnswer ask(GuideQuestion q, GuideFacts f) => MechanicGuide.answer(q, f);

  /// Every word of an answer, for checking what it says.
  String words(GuideAnswer a) => [
    a.headline,
    a.summary,
    ...a.notes,
    ?a.footnote,
    for (final s in a.sections) ...[
      s.title,
      for (final i in s.items)
        switch (i) {
          GuideCodeItem() => '${i.code.code} ${i.code.status.label}',
          GuideStepItem() => '${i.title} ${i.detail ?? ''}',
          GuideFactItem() => '${i.label}: ${i.value}',
          GuideReadingItem() => i.note,
          GuideTextItem() => '${i.title ?? ''} ${i.text}',
          GuideBulletItem() => i.text,
        },
    ],
  ].join('\n');

  /// Recently cleared: no stored or pending codes, but P0420 is kept.
  final permanentOnly = GuideFacts(
    takenAt: now,
    connected: true,
    scanState: FaultScanState.complete,
    scannedAt: scannedAt,
    permanent: [code('P0420', DtcStatus.permanent)],
    milOn: false,
    reportedCount: 0,
    monitor: readiness(catalystReady: false),
  );

  group('Only a permanent code', () {
    test('codes: says it plainly, never "No fault codes"', () {
      final a = ask(GuideQuestion.codes, permanentOnly);
      expect(a.headline, '1 permanent code');
      expect(a.tone, isNot(GuideTone.good));
      expect(
        a.summary,
        'Your car didn’t report any stored or pending codes, but it still '
        'keeps P0420 as a permanent code – a fault its own self-tests '
        'haven’t yet confirmed is fixed.',
      );
      final section = a.sections.first;
      expect(section.title, 'Permanent codes');
      final item = section.items.first as GuideCodeItem;
      expect(item.code.code, 'P0420');
      expect(item.code.status, DtcStatus.permanent);
      expect(words(a), contains('clearing the codes doesn’t remove it'));
    });

    test('no other answer is an all-clear either', () {
      for (final q in [
        GuideQuestion.codes,
        GuideQuestion.checkFirst,
        GuideQuestion.safety,
        GuideQuestion.cost,
        GuideQuestion.readiness,
      ]) {
        final a = ask(q, permanentOnly);
        expect(a.tone, isNot(GuideTone.good), reason: q.text);
        expect(
          a.headline,
          isNot(
            anyOf(
              'No fault codes',
              'No warning signs found',
              'No repair to price',
              'Nothing specific from this scan',
            ),
          ),
          reason: q.text,
        );
      }
    });

    test('check first: have it checked, marked as permanent', () {
      final a = ask(GuideQuestion.checkFirst, permanentOnly);
      expect(a.headline, 'Start with P0420: Catalytic converter efficiency');
      final steps = a.sections.single.items.cast<GuideStepItem>();
      final step = steps.firstWhere((s) => s.title.startsWith('Have P0420'));
      expect(step.title, 'Have P0420 checked – Catalytic converter efficiency');
      expect(step.detail, startsWith('It’s a permanent code'));
      // A permanent code can't be cleared anyway.
      expect(
        steps.map((s) => s.title),
        isNot(contains('Keep the codes stored until a mechanic has seen them')),
      );
    });

    test('safety and cost go by the code’s own guidance', () {
      final safety = ask(GuideQuestion.safety, permanentOnly);
      expect(safety.headline, 'Check soon');
      expect(words(safety), contains('P0420 (permanent) · Check soon'));
      final cost = ask(GuideQuestion.cost, permanentOnly);
      expect(cost.headline, 'Depends on the diagnosis');
      expect(words(cost), isNot(contains('Keep the codes stored')));
    });

    test('readiness: an inspection may not accept it', () {
      final a = ask(GuideQuestion.readiness, permanentOnly);
      expect(a.tone, GuideTone.notice);
      expect(a.summary, contains('still keeps P0420 as a permanent code'));
      // All ready but for a permanent code: never "that's what an emissions
      // check looks for".
      final allReady = GuideFacts(
        takenAt: now,
        scanState: FaultScanState.complete,
        scannedAt: scannedAt,
        permanent: [code('P0420', DtcStatus.permanent)],
        milOn: false,
        monitor: readiness(),
      );
      final b = ask(GuideQuestion.readiness, allReady);
      expect(b.tone, GuideTone.notice);
      expect(b.summary, isNot(contains('looks for')));
      expect(b.summary, contains('may not accept the car'));
    });

    test('the demo car with its codes recently cleared', () async {
      final rig = await ScenarioRig.start(SimulationScenario.recentlyCleared);
      final facts = GuideFacts.capture(
        connection: rig.connection,
        faults: rig.faults,
        live: rig.live,
      );
      expect(facts.codes, isEmpty);
      expect(facts.permanent?.map((c) => c.code), ['P0420']);
      expect(facts.allCodes.map((c) => c.code), ['P0420']);
      final a = ask(GuideQuestion.codes, facts);
      expect(a.headline, '1 permanent code');
      expect(a.tone, isNot(GuideTone.good));
    });
  });

  test('a stored code that is also permanent says so once', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.complete,
      scannedAt: scannedAt,
      stored: [code('P0420'), code('P0301')],
      permanent: [code('P0420', DtcStatus.permanent)],
      milOn: true,
      reportedCount: 2,
      monitor: readiness(milOn: true, dtcCount: 2),
    );
    final a = ask(GuideQuestion.codes, f);
    expect(a.headline, '2 codes found');
    final permanent = a.sections.firstWhere(
      (s) => s.title == 'Permanent codes',
    );
    // Not listed twice: just said.
    expect(permanent.items.whereType<GuideCodeItem>(), isEmpty);
    expect(
      (permanent.items.first as GuideTextItem).text,
      'P0420 is also kept as a permanent code.',
    );
  });

  test('none kept, or not reported: nothing is said about them', () {
    for (final permanent in [null, const <DiagnosticTroubleCode>[]]) {
      final f = GuideFacts(
        takenAt: now,
        connected: true,
        scanState: FaultScanState.complete,
        scannedAt: scannedAt,
        permanent: permanent,
        milOn: false,
        reportedCount: 0,
        monitor: readiness(),
      );
      final a = ask(GuideQuestion.codes, f);
      expect(a.headline, 'No fault codes');
      expect(words(a), isNot(contains('ermanent')));
    }
  });

  group('Counters at the top of their range', () {
    const capped = ClearedHistory(
      warmUps: 255,
      distanceKm: 65535,
      minutes: 65535,
      milDistanceKm: 65535,
      milMinutes: 65535,
    );

    test('readiness: "or more", never the cap as a fact', () {
      final f = GuideFacts(
        takenAt: now,
        scanState: FaultScanState.complete,
        scannedAt: scannedAt,
        monitor: readiness(),
        sinceCleared: capped,
      );
      final text = words(ask(GuideQuestion.readiness, f));
      expect(text, contains('Warm-ups: 255 or more'));
      expect(text, contains('Distance: 65,535 km or more'));
      expect(text, contains('Engine time: 1,092 h or more'));
      expect(text, isNot(contains('1092 h 15 min')));
    });

    test('codes: the light-on counters too', () {
      final f = GuideFacts(
        takenAt: now,
        scanState: FaultScanState.complete,
        scannedAt: scannedAt,
        stored: [code('P0301')],
        milOn: true,
        reportedCount: 1,
        sinceCleared: capped,
      );
      final text = words(ask(GuideQuestion.codes, f));
      expect(text, contains('Driven with it on: 65,535 km or more'));
      expect(text, contains('Engine time with it on: 1,092 h or more'));
    });

    test('below the cap, the car’s own number', () {
      final f = GuideFacts(
        takenAt: now,
        scanState: FaultScanState.complete,
        scannedAt: scannedAt,
        monitor: readiness(),
        sinceCleared: const ClearedHistory(
          warmUps: 41,
          distanceKm: 1204,
          minutes: 312,
        ),
      );
      final text = words(ask(GuideQuestion.readiness, f));
      expect(text, contains('Warm-ups: 41'));
      expect(text, contains('Distance: 1,204 km'));
      expect(text, contains('Engine time: 5 h 12 min'));
    });
  });
}
