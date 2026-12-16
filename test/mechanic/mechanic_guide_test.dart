import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/dtc_guidance.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

/// The built-in guide answers deterministically from a snapshot of facts.
/// These tests pin its honesty rules: unknown is never "fine", nothing is
/// invented, and every answer says where it came from.
void main() {
  final now = DateTime(2026, 10, 26, 14, 30);
  final scannedAt = DateTime(2026, 10, 26, 14, 25);

  DiagnosticTroubleCode code(String c, [DtcStatus s = DtcStatus.stored]) =>
      DiagnosticTroubleCode(code: c, status: s);

  GuideReading reading(String key, double value, {bool? running}) {
    final info = MetricCatalog.forKey(key)!;
    return GuideReading(
      info: info,
      value: value,
      status: info.statusOf(value, engineRunning: running),
    );
  }

  MonitorStatus monitors({
    bool milOn = false,
    int dtcCount = 0,
    List<ReadinessMonitor> notReady = const [],
  }) => MonitorStatus(
    milOn: milOn,
    dtcCount: dtcCount,
    monitors: [
      for (final m in [
        ReadinessMonitor.misfire,
        ReadinessMonitor.fuelSystem,
        ReadinessMonitor.components,
        ReadinessMonitor.catalyst,
        ReadinessMonitor.evapSystem,
        ReadinessMonitor.o2Sensor,
      ])
        MonitorState(
          monitor: m,
          available: true,
          complete: !notReady.contains(m),
        ),
    ],
  );

  final noScan = GuideFacts(takenAt: now);

  final checkEngine = GuideFacts(
    takenAt: now,
    connected: true,
    simulated: true,
    scanState: FaultScanState.complete,
    scannedAt: scannedAt,
    stored: [code('P0420'), code('P0301')],
    pending: [code('P0302', DtcStatus.pending)],
    milOn: true,
    reportedCount: 2,
    monitor: monitors(milOn: true, dtcCount: 2),
    sinceCleared: const ClearedHistory(
      warmUps: 41,
      distanceKm: 1204,
      minutes: 1860,
      milDistanceKm: 148,
      milMinutes: 312,
    ),
    freezeFrame: FreezeFrame(
      triggerCode: 'P0301',
      values: const {Pids.rpm: 2140, Pids.speed: 62, Pids.runTime: 754},
      readAt: now,
    ),
    readings: [
      reading('coolant_temp', 88, running: true),
      reading('distance_with_mil', 148, running: true),
    ],
    engineRunning: true,
  );

  final healthy = GuideFacts(
    takenAt: now,
    connected: true,
    scanState: FaultScanState.complete,
    scannedAt: scannedAt,
    milOn: false,
    monitor: monitors(),
    readings: [
      reading('coolant_temp', 91, running: true),
      reading('module_voltage', 14.1, running: true),
      reading('engine_load', 22, running: true),
    ],
    engineRunning: true,
  );

  GuideAnswer ask(GuideQuestion q, GuideFacts f, {String? focus}) =>
      MechanicGuide.answer(q, f, focusCode: focus);

  /// Every word of an answer, for checking what it says.
  String words(GuideAnswer a) => [
    a.headline,
    a.summary,
    ...a.notes,
    ?a.footnote,
    ...a.basedOn,
    for (final s in a.sections) ...[
      s.title,
      for (final i in s.items)
        switch (i) {
          GuideCodeItem() => '${i.code.code} ${i.meaning}',
          GuideStepItem() => '${i.title} ${i.detail ?? ''} ${i.who.label}',
          GuideFactItem() => '${i.label} ${i.value}',
          GuideReadingItem() => '${i.reading.valueText} ${i.note}',
          GuideTextItem() => '${i.title ?? ''} ${i.text}',
          GuideBulletItem() => i.text,
        },
    ],
  ].join('\n');

  test('the six questions, in order, with their exact wording', () {
    expect(GuideQuestion.values.map((q) => q.text), [
      'What do my codes mean?',
      'What should I check first?',
      'Is it safe to keep driving?',
      'Could this be expensive?',
      'Is my car ready for an inspection?',
      'What do these readings mean?',
    ]);
    expect(MechanicGuide.answerAll(noScan), hasLength(6));
  });

  group('before any scan', () {
    test('nothing is ever an all-clear', () {
      for (final a in MechanicGuide.answerAll(noScan)) {
        expect(a.tone, isNot(GuideTone.good), reason: a.question.text);
        expect(a.headline, isNot(contains('No fault codes')));
      }
    });

    test('code questions lead to connecting, or the demo', () {
      final a = ask(GuideQuestion.codes, noScan);
      expect(a.headline, 'Codes not read yet');
      expect(a.actions, [GuideAction.connect, GuideAction.demo]);
      final connected = GuideFacts(takenAt: now, connected: true);
      expect(ask(GuideQuestion.codes, connected).actions, [GuideAction.scan]);
    });

    test('safety is "not known yet", with when to pull over', () {
      final a = ask(GuideQuestion.safety, noScan);
      expect(a.headline, 'Not known yet');
      expect(a.tone, GuideTone.neutral);
      expect(words(a), contains('Pull over and switch off if'));
      expect(a.footnote, contains('Never use your phone while driving'));
    });

    test('readiness and readings say what they need', () {
      expect(ask(GuideQuestion.readiness, noScan).headline, 'Not known yet');
      expect(
        words(ask(GuideQuestion.readiness, noScan)),
        contains(MonitorCatalog.aboutReadiness),
      );
      expect(
        ask(GuideQuestion.readings, noScan).headline,
        'Connect to see them',
      );
    });
  });

  test('a scan the car did not answer is unknown, not "no codes"', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.unreadable,
      scannedAt: scannedAt,
      reportedCount: 2,
      crossChecks: const [
        'The vehicle reports 2 stored codes, but they could not be read.',
      ],
    );
    for (final q in [GuideQuestion.codes, GuideQuestion.cost]) {
      final a = ask(q, f);
      expect(a.headline, 'Codes couldn’t be read');
      expect(a.summary, contains('not an all-clear'));
      expect(a.notes, f.crossChecks);
    }
    expect(ask(GuideQuestion.safety, f).tone, isNot(GuideTone.good));
    expect(ask(GuideQuestion.checkFirst, f).headline, 'Scan again first');
  });

  group('a check-engine scan', () {
    test('codes: most urgent first, stored before pending, with titles', () {
      final a = ask(GuideQuestion.codes, checkEngine);
      expect(a.headline, '3 codes found');
      expect(a.summary, contains('2 stored codes and 1 pending code'));
      final codes = a.sections.first.items.cast<GuideCodeItem>();
      expect(codes.map((c) => c.code.code), ['P0301', 'P0302', 'P0420']);
      expect(codes.first.meaning, 'Cylinder 1 Misfire Detected');
      expect(a.tone, GuideTone.caution);
      expect(a.footnote, DtcGuidance.diagnosisNote);
    });

    test('codes: the freeze frame is the car\'s own, labelled not live', () {
      final text = words(ask(GuideQuestion.codes, checkEngine));
      expect(text, contains('When P0301 was stored'));
      expect(text, contains('2140 rpm'));
      expect(text, contains('62 km/h'));
      expect(text, contains('12 min 34 s'), reason: 'run time, readable');
      expect(text, contains('aren’t live'));
      expect(text, contains('Driven with it on 148 km'));
    });

    test('a code asked about elsewhere comes first', () {
      final a = ask(GuideQuestion.codes, checkEngine, focus: 'p0420');
      expect(
        (a.sections.first.items.first as GuideCodeItem).code.code,
        'P0420',
      );
    });

    test('check first: misfires grouped, workshop steps marked', () {
      final a = ask(GuideQuestion.checkFirst, checkEngine);
      expect(a.headline, 'Start with P0301: Engine misfire');
      final steps = a.sections.single.items.cast<GuideStepItem>();
      expect(
        steps.first.title,
        'Have P0301 and P0302 diagnosed – Engine misfire',
      );
      expect(steps.first.who, GuideWho.workshop);
      expect(steps.last.title, contains('Keep the codes stored'));
      expect(steps.last.who, GuideWho.you);
      // The light-on counters are history, not something to check.
      expect(words(a), isNot(contains('Distance driven with')));
      expect(a.actions, contains(GuideAction.report));
    });

    test('safety: inspect promptly, from the guidance', () {
      final a = ask(GuideQuestion.safety, checkEngine);
      expect(a.headline, 'Inspect promptly');
      expect(a.tone, GuideTone.caution);
      expect(words(a), contains('P0301, P0302 · Inspect promptly'));
      expect(a.basedOn, [
        'Scan at 2:25\u00a0PM',
        'Readings at 2:30\u00a0PM',
        'Simulated data',
      ]);
    });

    test('cost: explains what drives it and never invents a price', () {
      final a = ask(GuideQuestion.cost, checkEngine);
      expect(a.headline, 'Depends on the diagnosis');
      final text = words(a);
      expect(text, contains('can’t price a repair'));
      expect(text, contains('written quote'));
      expect(text, isNot(contains(r'$')));
      expect(text, isNot(matches(RegExp(r'\d+\s*(dollars|AUD|bucks)'))));
      expect(a.actions, [GuideAction.report]);
    });

    test('readiness: finished tests, but the light is on', () {
      final a = ask(GuideQuestion.readiness, checkEngine);
      expect(a.headline, 'All 6 tests ready · light on');
      expect(a.tone, GuideTone.caution);
      expect(a.summary, contains('get the fault fixed before an inspection'));
      expect(a.score?.value, 6);
      expect(words(a), contains('roadworthy or safety inspection'));
    });

    test('readings: the light-on distance is explained, coolant is fine', () {
      final a = ask(GuideQuestion.readings, checkEngine);
      expect(a.headline, '1 reading outside typical');
      final out = a.sections.first.items.single as GuideReadingItem;
      expect(out.reading.key, 'distance_with_mil');
      expect(out.note, out.reading.info.whenToWorry);
      expect(words(a), contains('Coolant 88 °C'));
    });
  });

  group('a healthy car', () {
    test('no codes and no warning signs – with honest limits', () {
      expect(ask(GuideQuestion.codes, healthy).headline, 'No fault codes');
      expect(ask(GuideQuestion.codes, healthy).tone, GuideTone.good);
      final safety = ask(GuideQuestion.safety, healthy);
      expect(safety.headline, 'No warning signs found');
      expect(safety.summary, contains('can’t check tyres, brakes'));
      expect(ask(GuideQuestion.cost, healthy).headline, 'No repair to price');
      expect(
        ask(GuideQuestion.readiness, healthy).headline,
        'All 6 tests ready',
      );
      expect(ask(GuideQuestion.readings, healthy).headline, 'Nothing to flag');
      expect(
        ask(GuideQuestion.checkFirst, healthy).headline,
        'Nothing specific from this scan',
      );
    });

    test('pending codes that were not read keep it from being all clear', () {
      final f = GuideFacts(
        takenAt: now,
        connected: true,
        scanState: FaultScanState.storedOnly,
        scannedAt: scannedAt,
      );
      expect(ask(GuideQuestion.codes, f).headline, 'No stored codes');
      expect(ask(GuideQuestion.codes, f).tone, isNot(GuideTone.good));
      expect(ask(GuideQuestion.safety, f).tone, isNot(GuideTone.good));
      expect(ask(GuideQuestion.cost, f).tone, isNot(GuideTone.good));
    });
  });

  test('a stop-and-inspect code says stop, with its own safety note', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.complete,
      scannedAt: scannedAt,
      stored: [code('P0171'), code('P0524')],
    );
    final safety = ask(GuideQuestion.safety, f);
    expect(safety.headline, 'Stop and inspect');
    expect(safety.tone, GuideTone.alert);
    expect(safety.summary, contains('Low oil pressure'));
    final first = ask(GuideQuestion.checkFirst, f);
    expect(first.headline, 'Start with P0524: Engine oil pressure');
    final steps = first.sections.single.items.cast<GuideStepItem>();
    expect(steps.first.title, startsWith('Stop safely and check it: P0524'));
    expect(
      steps.any((s) => s.title.contains('dipstick')),
      isTrue,
      reason: 'the owner quick check is offered',
    );
  });

  test('an overheating engine says stop, from the reading alone', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.complete,
      scannedAt: scannedAt,
      readings: [reading('coolant_temp', 118, running: true)],
      engineRunning: true,
    );
    final a = ask(GuideQuestion.safety, f);
    expect(a.headline, 'Stop and inspect');
    expect(a.summary, contains('radiator cap'));
    expect(ask(GuideQuestion.readings, f).tone, GuideTone.alert);
    expect(
      ask(GuideQuestion.checkFirst, f).headline,
      'Start with engine coolant temperature',
    );
  });

  test('a low battery points to the battery test', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      readings: [reading('module_voltage', 12.1, running: false)],
      engineRunning: false,
    );
    final a = ask(GuideQuestion.readings, f);
    expect(a.headline, '1 reading outside typical');
    expect(a.actions, [GuideAction.batteryTest]);
    expect(a.footnote, contains('engine off'));
  });

  test('readiness: what has not finished, and since when', () {
    final f = GuideFacts(
      takenAt: now,
      connected: true,
      scanState: FaultScanState.complete,
      scannedAt: scannedAt,
      monitor: monitors(
        notReady: [ReadinessMonitor.catalyst, ReadinessMonitor.evapSystem],
      ),
      sinceCleared: const ClearedHistory(warmUps: 2, distanceKm: 12),
    );
    final a = ask(GuideQuestion.readiness, f);
    expect(a.headline, '4 of 6 tests ready');
    expect(a.tone, GuideTone.notice);
    final text = words(a);
    expect(text, contains('Not finished yet'));
    expect(text, contains(MonitorCatalog.forKey('catalyst')!.whyNotReady));
    expect(text, contains('Distance 12 km'));
    expect(text, contains('Warm-ups 2'));
  });

  test('a car that reports no readiness is "not reported", never ready', () {
    final f = GuideFacts(
      takenAt: now,
      scanState: FaultScanState.complete,
      scannedAt: scannedAt,
      monitor: const MonitorStatus(milOn: false, dtcCount: 0),
    );
    final a = ask(GuideQuestion.readiness, f);
    expect(a.headline, 'Not reported');
    expect(a.tone, GuideTone.neutral);
  });

  test('simulated data is always labelled', () {
    for (final a in MechanicGuide.answerAll(checkEngine)) {
      expect(a.basedOn, contains('Simulated data'), reason: a.question.text);
    }
    for (final a in MechanicGuide.answerAll(healthy)) {
      expect(a.basedOn, isNot(contains('Simulated data')));
    }
  });

  test('a code in a question passed from another screen is found', () {
    expect(
      MechanicGuide.codeIn(
        'What does P0301 mean for my car, and what should I check first?',
      ),
      'P0301',
    );
    expect(MechanicGuide.codeIn('what about u0100?'), 'U0100');
    expect(MechanicGuide.codeIn('Is it safe to keep driving?'), isNull);
  });

  test('times are written the way people say them', () {
    expect(GuideReading.durationText(754, 's'), '12 min 34 s');
    expect(GuideReading.durationText(312, 'min'), '5 h 12 min');
    expect(GuideReading.durationText(45, 's'), isNull);
    expect(GuideReading.durationText(1.5, 'V'), isNull);
  });

  test('the label every answer carries', () {
    expect(
      MechanicGuide.label,
      'Built-in guide – general information, not a diagnosis',
    );
  });
}
