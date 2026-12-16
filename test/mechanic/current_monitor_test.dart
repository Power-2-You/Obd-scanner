import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/current_monitor.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../history/report_rig.dart';

/// One rule decides the check-engine light, the stored-code count and
/// readiness for the Faults tab, the guide and reports: the newer of the
/// last scan and live data. A light that comes on after a clean scan is
/// never hidden behind that scan's all-clear.
void main() {
  final scanAt = DateTime(2026, 10, 27, 14, 31);
  final later = scanAt.add(const Duration(minutes: 20));
  const off = MonitorStatus(milOn: false, dtcCount: 0);
  const on1 = MonitorStatus(milOn: true, dtcCount: 1);

  group('Which reading counts', () {
    test('live data read after the scan wins, and says it is live', () {
      final m = CurrentMonitor.pick(
        scanned: off,
        scannedAt: scanAt,
        fresh: on1,
        freshAt: later,
      );
      expect(m.status, same(on1));
      expect(m.live, isTrue);
      expect(m.readAt, later);
      expect(m.milOn, isTrue);
      expect(m.reportedCount, 1);
      expect(m.changedSinceScan, isTrue);
    });

    test('live data read before the scan leaves the scan’s reading', () {
      final m = CurrentMonitor.pick(
        scanned: off,
        scannedAt: scanAt,
        fresh: on1,
        freshAt: scanAt.subtract(const Duration(seconds: 5)),
      );
      expect(m.status, same(off));
      expect(m.live, isFalse);
      expect(m.changedSinceScan, isFalse);
    });

    test('live data stands in when the scan read no status', () {
      final m = CurrentMonitor.pick(
        scannedAt: scanAt,
        fresh: on1,
        freshAt: scanAt.subtract(const Duration(minutes: 1)),
      );
      expect(m.status, same(on1));
      expect(m.live, isTrue);
      // Nothing to compare with, so nothing "changed".
      expect(m.changedSinceScan, isFalse);
    });

    test('without live data the scan’s reading stands', () {
      final m = CurrentMonitor.pick(scanned: off, scannedAt: scanAt);
      expect(m.status, same(off));
      expect(m.live, isFalse);
      expect(const CurrentMonitor().milOn, isNull);
    });

    test('"came on" only when the scan read the light off', () {
      CurrentMonitor after(MonitorStatus scanned, MonitorStatus now) =>
          CurrentMonitor.pick(
            scanned: scanned,
            scannedAt: scanAt,
            fresh: now,
            freshAt: later,
          );
      expect(after(off, on1).lightCameOn, isTrue);
      // On at the scan too, with another code since: changed, not "came on".
      final more = after(on1, const MonitorStatus(milOn: true, dtcCount: 2));
      expect(more.changedSinceScan, isTrue);
      expect(more.lightCameOn, isFalse);
      expect(after(on1, off).lightCameOn, isFalse);
      expect(after(off, off).lightCameOn, isFalse);
      // Nothing to compare with.
      expect(
        CurrentMonitor.pick(
          scannedAt: scanAt,
          fresh: on1,
          freshAt: later,
        ).lightCameOn,
        isFalse,
      );
    });
  });

  group('What a change since the scan says', () {
    List<String> notes(
      MonitorStatus scanned,
      MonitorStatus now, {
      int stored = 0,
      DateTime? today,
    }) =>
        CurrentMonitor.pick(
          scanned: scanned,
          scannedAt: scanAt,
          fresh: now,
          freshAt: later,
        ).notes(
          state: FaultScanState.complete,
          storedCount: stored,
          pendingCount: 0,
          now: today ?? later,
        );

    test('the light came on: one note, with the scan’s time', () {
      expect(notes(off, on1), [
        'The check-engine light came on after the last scan at 2:31\u00a0PM – '
            'scan again to read the new code.',
      ]);
      expect(
        notes(off, const MonitorStatus(milOn: true, dtcCount: 2)).single,
        endsWith('scan again to read the new codes.'),
      );
      expect(
        notes(off, const MonitorStatus(milOn: true, dtcCount: 0)).single,
        endsWith('scan again to see what your car has stored.'),
      );
    });

    test('the light went off: never called fixed', () {
      expect(
        notes(on1, const MonitorStatus(milOn: false, dtcCount: 1), stored: 1),
        [
          'The check-engine light went off after the last scan at 2:31\u00a0PM. '
              'That does not mean the fault is fixed – scan again to see what '
              'is stored now.',
        ],
      );
    });

    test('the stored-code count changed with the light as it was', () {
      expect(
        notes(on1, const MonitorStatus(milOn: true, dtcCount: 2), stored: 1),
        [
          'Your car now reports 2 stored codes, 1 more than at the last scan '
              'at 2:31\u00a0PM – scan again to read it.',
        ],
      );
      expect(
        notes(
          const MonitorStatus(milOn: true, dtcCount: 2),
          const MonitorStatus(milOn: true, dtcCount: 0),
          stored: 2,
        ),
        [
          'Your car now reports no stored codes, 2 fewer than at the last '
              'scan at 2:31\u00a0PM – scan again to see what is stored now.',
        ],
      );
    });

    test('a scan on another day gives its date', () {
      expect(
        notes(off, on1, today: DateTime(2026, 10, 28, 9)).single,
        contains('after the last scan at 2:31\u00a0PM, 27 Oct'),
      );
    });

    test('a live reading that agrees keeps the scan’s own cross-checks', () {
      const lightNoCodes = MonitorStatus(milOn: true, dtcCount: 0);
      final m = CurrentMonitor.pick(
        scanned: lightNoCodes,
        scannedAt: scanAt,
        fresh: lightNoCodes,
        freshAt: later,
      );
      expect(m.live, isTrue);
      expect(m.changedSinceScan, isFalse);
      expect(
        m.notes(
          state: FaultScanState.complete,
          storedCount: 0,
          pendingCount: 0,
        ),
        FaultScanChecks.notes(
          state: FaultScanState.complete,
          storedCount: 0,
          pendingCount: 0,
          reportedCount: 0,
          milOn: true,
        ),
      );
    });

    test('a scan with no status is checked against live data', () {
      final m = CurrentMonitor.pick(
        scannedAt: scanAt,
        fresh: on1,
        freshAt: later,
      );
      final checks = m.notes(
        state: FaultScanState.complete,
        storedCount: 0,
        pendingCount: 0,
      );
      expect(checks.single, contains('reports 1 stored code'));
    });
  });

  group('The light comes on after a clean scan (real controllers)', () {
    /// The reviewers' case: a complete, clean scan 20 minutes ago with the
    /// light off, then live data reads the light on with one stored code.
    Future<ScenarioRig> lightOnAfterScan() async {
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      expect(rig.faults.state, FaultScanState.complete);
      expect(rig.faults.monitor?.milOn, isFalse);
      expect(rig.faults.allCodes, isEmpty);
      final now = DateTime.now();
      rig.faults.scannedAt = now.subtract(const Duration(minutes: 20));
      rig.live
        ..monitorStatus = MonitorStatus(
          milOn: true,
          dtcCount: 1,
          monitors: rig.faults.monitor!.monitors,
        )
        ..slowValuesAt = now;
      return rig;
    }

    test('the dashboard’s live reading and the guide agree', () async {
      final rig = await lightOnAfterScan();
      final facts = GuideFacts.capture(
        connection: rig.connection,
        faults: rig.faults,
        live: rig.live,
      );
      expect(rig.live.freshMonitorStatus?.milOn, isTrue);
      expect(facts.milOn, isTrue);
      expect(facts.reportedCount, 1);
      expect(facts.monitor?.milOn, isTrue);
      expect(facts.changedSinceScan, isTrue);
      expect(
        facts.crossChecks.single,
        startsWith('The check-engine light came on after the last scan at'),
      );
    });

    test('no answer is an all-clear; each points back to a scan', () async {
      final rig = await lightOnAfterScan();
      final facts = GuideFacts.capture(
        connection: rig.connection,
        faults: rig.faults,
        live: rig.live,
      );
      for (final a in MechanicGuide.answerAll(facts)) {
        if (a.question == GuideQuestion.readings) continue; // readings only
        expect(a.tone, isNot(GuideTone.good), reason: a.question.text);
        expect(a.headline, isNot('No fault codes'));
        expect(a.headline, isNot('No warning signs found'));
      }

      final codes = MechanicGuide.answer(GuideQuestion.codes, facts);
      expect(codes.headline, 'No codes returned');
      expect(codes.notes, facts.crossChecks);
      expect(codes.actions, [GuideAction.scan]);

      final safety = MechanicGuide.answer(GuideQuestion.safety, facts);
      expect(safety.tone, GuideTone.caution);
      expect(safety.headline, 'Treat it as a fault');
      expect(safety.summary, contains('came on after your last scan'));
      expect(safety.actions, [GuideAction.scan]);

      final first = MechanicGuide.answer(GuideQuestion.checkFirst, facts);
      expect(first.headline, 'Scan again first');
      final steps = first.sections.single.items.cast<GuideStepItem>();
      expect(steps.first.title, 'Scan again');
      expect(steps.first.detail, facts.crossChecks.single);
      // The change is a reason to scan again, not to see a mechanic about a
      // mismatch that isn't one.
      expect(
        steps.map((s) => s.title),
        isNot(contains('Have a mechanic look into it')),
      );
      expect(first.actions, contains(GuideAction.scan));

      final cost = MechanicGuide.answer(GuideQuestion.cost, facts);
      expect(cost.headline, 'Not known yet');

      final readiness = MechanicGuide.answer(GuideQuestion.readiness, facts);
      expect(readiness.headline, endsWith('· light on'));
    });

    test(
      'the light coming back on outranks a minor code from the scan',
      () async {
        // Codes recently cleared: the scan found only the permanent P0420 – a
        // "check soon" code – with the light off. Then the light comes on.
        final rig = await ScenarioRig.start(SimulationScenario.recentlyCleared);
        expect(rig.faults.monitor?.milOn, isFalse);
        expect(rig.faults.permanentCodes.map((c) => c.code), ['P0420']);
        final now = DateTime.now();
        rig.faults.scannedAt = now.subtract(const Duration(minutes: 20));
        rig.live
          ..monitorStatus = MonitorStatus(
            milOn: true,
            dtcCount: 1,
            monitors: rig.faults.monitor!.monitors,
          )
          ..slowValuesAt = now;
        final facts = GuideFacts.capture(
          connection: rig.connection,
          faults: rig.faults,
          live: rig.live,
        );
        expect(facts.lightCameOn, isTrue);

        final safety = MechanicGuide.answer(GuideQuestion.safety, facts);
        expect(safety.tone, GuideTone.caution);
        expect(safety.headline, 'Treat it as a fault');
        expect(safety.summary, contains('came on after your last scan'));
        expect(safety.actions, [GuideAction.scan]);
        // What the scan did find is still shown.
        expect(safety.sections.first.title, 'What your scan shows');
        final first = safety.sections.first.items.first as GuideTextItem;
        expect(first.title, startsWith('P0420 (permanent)'));
      },
    );

    test('a light that was already on keeps the codes’ own guidance', () {
      final p0420 = DiagnosticTroubleCode(
        code: 'P0420',
        status: DtcStatus.stored,
      );
      final atScan = GuideFacts(
        takenAt: later,
        connected: true,
        scanState: FaultScanState.complete,
        scannedAt: scanAt,
        stored: [p0420],
        milOn: true,
        reportedCount: 1,
        monitor: on1,
      );
      final safety = MechanicGuide.answer(GuideQuestion.safety, atScan);
      expect(safety.headline, 'Check soon');
      expect(safety.actions, isEmpty);

      // On at the scan with no codes back, and the count changed since: the
      // light didn't "come on" after the scan, so it isn't said to have.
      final m = CurrentMonitor.pick(
        scanned: const MonitorStatus(milOn: true, dtcCount: 0),
        scannedAt: scanAt,
        fresh: on1,
        freshAt: later,
      );
      final changed = GuideFacts(
        takenAt: later,
        connected: true,
        scanState: FaultScanState.complete,
        scannedAt: scanAt,
        milOn: m.milOn,
        reportedCount: m.reportedCount,
        crossChecks: m.notes(
          state: FaultScanState.complete,
          storedCount: 0,
          pendingCount: 0,
          now: later,
        ),
        changedSinceScan: m.changedSinceScan,
        lightCameOn: m.lightCameOn,
        monitor: m.status,
      );
      final b = MechanicGuide.answer(GuideQuestion.safety, changed);
      expect(b.headline, 'Treat it as a fault');
      expect(b.summary, isNot(contains('came on after')));
      expect(b.notes.single, contains('1 more than at the last scan'));
      expect(b.actions, [GuideAction.scan]);
    });

    test('a live reading that agrees with the scan changes nothing', () async {
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      rig.faults.scannedAt = DateTime.now().subtract(
        const Duration(minutes: 2),
      );
      rig.live.slowValuesAt = DateTime.now();
      final m = CurrentMonitor.of(rig.faults, rig.live);
      expect(m.live, isTrue);
      expect(m.changedSinceScan, isFalse);
      final facts = GuideFacts.capture(
        connection: rig.connection,
        faults: rig.faults,
        live: rig.live,
      );
      expect(facts.crossChecks, isEmpty);
      expect(
        MechanicGuide.answer(GuideQuestion.codes, facts).headline,
        'No fault codes',
      );
    });
  });
}
