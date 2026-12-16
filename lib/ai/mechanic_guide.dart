import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../dtc/dtc.dart';
import '../dtc/dtc_guidance.dart';
import '../obd/metric_catalog.dart';
import '../obd/pids.dart';
import 'fault_format.dart';
import 'guide_facts.dart';

export 'guide_facts.dart';

/// The questions the built-in guide answers. The same questions are always
/// offered; what changes is the answer.
enum GuideQuestion {
  codes('What do my codes mean?'),
  checkFirst('What should I check first?'),
  safety('Is it safe to keep driving?'),
  cost('Could this be expensive?'),
  readiness('Is my car ready for an inspection?'),
  readings('What do these readings mean?');

  const GuideQuestion(this.text);
  final String text;
}

/// What an answer's verdict means, for its status dot. `neutral` covers
/// "not known yet" and plain information – it is never an all-clear.
enum GuideTone { good, neutral, notice, caution, alert }

/// Something the person can do next from an answer.
enum GuideAction { connect, demo, scan, report, batteryTest }

/// Who a suggested check is for.
enum GuideWho {
  you('You can do this'),
  workshop('Best done by a workshop');

  const GuideWho(this.label);
  final String label;
}

/// One piece of an answer. The screen draws each kind its own way.
sealed class GuideItem {
  const GuideItem();
}

/// A fault code with its standard title and the app's general guidance.
class GuideCodeItem extends GuideItem {
  const GuideCodeItem({
    required this.code,
    required this.guidance,
    required this.meaning,
  });

  final DiagnosticTroubleCode code;
  final DtcGuidance guidance;

  /// The code's generic title, or a plain note that the app has none.
  final String meaning;

  /// Whether [meaning] is the code's real title.
  bool get described => code.description != null;
}

/// A suggested check, in order.
class GuideStepItem extends GuideItem {
  const GuideStepItem(this.title, {this.detail, this.who = GuideWho.you});
  final String title;
  final String? detail;
  final GuideWho who;
}

/// A label and a value, e.g. a freeze-frame reading.
class GuideFactItem extends GuideItem {
  const GuideFactItem(this.label, this.value);
  final String label;
  final String value;
}

/// A current reading with what it means.
class GuideReadingItem extends GuideItem {
  const GuideReadingItem(this.reading, {required this.note});
  final GuideReading reading;
  final String note;
}

/// A paragraph, optionally with a short title.
class GuideTextItem extends GuideItem {
  const GuideTextItem(this.text, {this.title});
  final String text;
  final String? title;
}

/// One line of a bulleted list.
class GuideBulletItem extends GuideItem {
  const GuideBulletItem(this.text);
  final String text;
}

@immutable
class GuideSection {
  const GuideSection(this.title, this.items);
  final String title;
  final List<GuideItem> items;
}

/// Progress out of a total, e.g. readiness tests finished.
@immutable
class GuideScore {
  const GuideScore(this.value, this.max);
  final int value;
  final int max;
}

/// One answer from the built-in guide. Worked out on the phone from a
/// [GuideFacts] snapshot – general information, never a diagnosis.
@immutable
class GuideAnswer {
  const GuideAnswer({
    required this.question,
    required this.tone,
    required this.headline,
    required this.summary,
    this.sections = const [],
    this.notes = const [],
    this.actions = const [],
    this.footnote,
    this.basedOn = const [],
    this.score,
  });

  final GuideQuestion question;
  final GuideTone tone;

  /// A few words that answer the question at a glance.
  final String headline;

  /// One or two plain sentences.
  final String summary;
  final List<GuideSection> sections;

  /// Things that do not add up, shown as cautions.
  final List<String> notes;
  final List<GuideAction> actions;
  final String? footnote;

  /// Where the answer came from, e.g. "Scan at 11:03 PM", "Simulated data".
  final List<String> basedOn;
  final GuideScore? score;
}

/// The built-in mechanic guide. Every answer is worked out on the phone,
/// deterministically, from the scan, the current readings and the app's own
/// knowledge (`DtcDatabase`, `DtcGuidance`, `MetricCatalog`,
/// `MonitorCatalog`). Nothing is sent anywhere, nothing is guessed, and
/// nothing unknown is ever presented as fine.
abstract final class MechanicGuide {
  /// Shown on every answer.
  static const label = 'Built-in guide – general information, not a diagnosis';

  /// Shown once under the questions.
  static const disclaimer =
      'Answers come from your scan and the app’s built-in knowledge, worked '
      'out on this phone. They’re general information, not a diagnosis – '
      'have a qualified mechanic inspect your car before you replace parts, '
      'or if you’re worried about safety.';

  static GuideAnswer answer(
    GuideQuestion question,
    GuideFacts facts, {
    String? focusCode,
  }) => switch (question) {
    GuideQuestion.codes => _codes(facts, focusCode),
    GuideQuestion.checkFirst => _checkFirst(facts, focusCode),
    GuideQuestion.safety => _safety(facts),
    GuideQuestion.cost => _cost(facts),
    GuideQuestion.readiness => _readiness(facts),
    GuideQuestion.readings => _readings(facts),
  };

  static List<GuideAnswer> answerAll(GuideFacts facts, {String? focusCode}) => [
    for (final q in GuideQuestion.values)
      answer(q, facts, focusCode: focusCode),
  ];

  /// The first trouble code in [text] (e.g. a question passed from a fault
  /// screen), or null.
  static String? codeIn(String text) =>
      RegExp(r'\b[PCBU][0-3][0-9A-F]{3}\b')
          .firstMatch(text.toUpperCase())
          ?.group(0);

  // ------------------------------------------------------------- codes --

  static GuideAnswer _codes(GuideFacts f, String? focus) {
    const q = GuideQuestion.codes;
    if (f.scanning) return _reading(q, f);
    if (!f.scanned) {
      return _notScanned(
        q,
        f,
        sections: const [
          GuideSection('About fault codes', [
            GuideTextItem(
              'A fault code like P0301 means one of your car’s computers saw '
              'something out of range during a self-test. The letter shows the '
              'area – P for engine and transmission, B for body, C for '
              'chassis, U for communication between modules.',
            ),
            GuideTextItem(
              'Stored codes are confirmed faults. Pending codes were seen once '
              'and are waiting to be confirmed.',
            ),
          ]),
        ],
      );
    }
    if (!f.codesKnown) {
      return _unreadable(q, f, sections: [?_permanentSection(f, const [])]);
    }
    final codes = _ordered(f, focus);
    final complete = f.scanState == FaultScanState.complete;
    if (codes.isEmpty && f.permanentOnly.isNotEmpty) {
      return _permanentOnly(f, focus);
    }
    if (codes.isEmpty) {
      // Never "no fault codes" while the light is on, whatever the scan said.
      final clean = complete && f.crossChecks.isEmpty && f.milOn != true;
      return GuideAnswer(
        question: q,
        tone: clean ? GuideTone.good : GuideTone.notice,
        headline: clean
            ? 'No fault codes'
            : complete
            ? 'No codes returned'
            : 'No stored codes',
        summary: clean
            ? 'Your car didn’t report any stored or pending fault codes.'
            : complete
            ? 'No codes came back, but your car’s own report doesn’t match – '
                  'see the note below.'
            : 'No stored codes were reported, but your car didn’t answer the '
                  'request for pending codes, so those are unknown.',
        sections: const [_whatCodesCover],
        notes: f.crossChecks,
        actions: f.connected && !clean ? const [GuideAction.scan] : const [],
        basedOn: _basis(f, scan: true),
      );
    }

    final stored = f.stored.length, pending = f.pending.length;
    final count = [
      if (stored > 0) _plural(stored, 'stored code'),
      if (pending > 0) _plural(pending, 'pending code'),
    ].join(' and ');
    final sections = <GuideSection>[
      GuideSection('Your codes', [for (final c in codes) _codeItem(c)]),
    ];
    final frame = _freezeFrame(f);
    if (frame != null) sections.add(frame);
    final light = _lightHistory(f);
    if (light != null) sections.add(light);
    final permanent = _permanentSection(f, codes);
    if (permanent != null) sections.add(permanent);
    return GuideAnswer(
      question: q,
      tone: _toneFor(DtcGuidance.forCode(codes.first).level),
      headline: codes.length == 1
          ? '1 code: ${DtcGuidance.forCode(codes.first).family}'
          : '${codes.length} codes found',
      summary:
          'Your car reported $count. Each one points to a system that failed '
          'a self-test – here’s what they mean, most urgent first.',
      sections: sections,
      notes: [
        if (!complete)
          'Pending codes couldn’t be read, so there may be more than these.',
        ...f.crossChecks,
      ],
      actions: f.connected && f.changedSinceScan
          ? const [GuideAction.scan]
          : const [],
      footnote: DtcGuidance.diagnosisNote,
      basedOn: _basis(f, scan: true),
    );
  }

  /// No stored or pending codes, but the car still keeps a permanent one: a
  /// fault its self-tests haven't confirmed fixed. Never "no fault codes".
  static GuideAnswer _permanentOnly(GuideFacts f, String? focus) {
    final kept = _ordered(f, focus, withPermanent: true);
    final one = kept.length == 1;
    final names = _list([for (final c in kept) c.code]);
    final none = f.scanState == FaultScanState.complete
        ? 'Your car didn’t report any stored or pending codes'
        : 'Your car didn’t report any stored codes or answer the request for '
              'pending ones';
    final what = one
        ? 'a permanent code – a fault its own self-tests haven’t yet '
              'confirmed is fixed'
        : 'permanent codes – faults its own self-tests haven’t yet confirmed '
              'are fixed';
    return GuideAnswer(
      question: GuideQuestion.codes,
      tone: _toneFor(DtcGuidance.forCode(kept.first).level),
      headline: one ? '1 permanent code' : '${kept.length} permanent codes',
      summary: '$none, but it still keeps $names as $what.',
      sections: [
        ?_permanentSection(f, const [], focus: focus),
        _whatCodesCover,
      ],
      notes: f.crossChecks,
      actions: f.connected && f.changedSinceScan
          ? const [GuideAction.scan]
          : const [],
      footnote: DtcGuidance.diagnosisNote,
      basedOn: _basis(f, scan: true),
    );
  }

  static const _permanentMeaning =
      'A permanent code stays until the car’s own self-tests confirm the '
      'fault is fixed – clearing the codes doesn’t remove it. Once the fault '
      'is repaired, the code goes after the self-test for it has run and '
      'passed, which can take a few drives.';

  /// The car's permanent codes: any not already in [listed] as code items,
  /// then what a permanent code means. Null when it reported none.
  static GuideSection? _permanentSection(
    GuideFacts f,
    List<DiagnosticTroubleCode> listed, {
    String? focus,
  }) {
    final permanent = f.permanent ?? const <DiagnosticTroubleCode>[];
    if (permanent.isEmpty) return null;
    final shown = {for (final c in listed) c.code};
    final also = {
      for (final c in permanent)
        if (shown.contains(c.code)) c.code,
    }.toList();
    final extra = [
      for (final c in _ordered(f, focus, withPermanent: true))
        if (c.status == DtcStatus.permanent && !shown.contains(c.code)) c,
    ];
    return GuideSection('Permanent codes', [
      for (final c in extra) _codeItem(c),
      if (also.isNotEmpty)
        GuideTextItem(
          '${_list(also)} ${also.length == 1 ? 'is' : 'are'} also kept as '
          '${also.length == 1 ? 'a permanent code' : 'permanent codes'}.',
        ),
      const GuideTextItem(_permanentMeaning),
    ]);
  }

  static const _whatCodesCover = GuideSection('What the scan covers', [
    GuideTextItem(
      'Fault codes come from your car’s engine, transmission and emissions '
      'computers. They don’t cover wear such as tyres, brakes or suspension, '
      'so a clean scan isn’t a full safety check.',
    ),
  ]);

  static GuideCodeItem _codeItem(DiagnosticTroubleCode c) => GuideCodeItem(
    code: c,
    guidance: DtcGuidance.forCode(c),
    meaning:
        c.description ??
        (c.definitionType == DtcDefinitionType.manufacturer
            ? 'Manufacturer-specific code – its meaning depends on the make.'
            : 'This code isn’t in the app’s list of generic codes.'),
  );

  /// Readings worth showing from a freeze frame, in a sensible order.
  static const _frameKeys = [
    'rpm',
    'speed',
    'coolant_temp',
    'engine_load',
    'fuel_system_status',
    'stft_b1',
    'ltft_b1',
    // Bank 2's, when the frame holds them (a lean bank-2 code, say).
    'stft_b2',
    'ltft_b2',
    'intake_air_temp',
    'throttle',
    'module_voltage',
    'run_time',
  ];

  static GuideSection? _freezeFrame(GuideFacts f) {
    final frame = f.freezeFrame;
    if (frame == null || frame.isEmpty) return null;
    final facts = <GuideItem>[];
    for (final key in _frameKeys) {
      final def = Pids.byKey(key);
      final v = frame.valueByKey(key);
      if (def == null || v == null) continue;
      final label = MetricCatalog.forKey(key)?.shortTitle ?? def.shortName;
      facts.add(
        GuideFactItem(
          label,
          GuideReading.durationText(v, def.unit) ?? def.formatValue(v),
        ),
      );
    }
    if (facts.isEmpty) return null;
    final trigger = frame.triggerCode;
    return GuideSection(
      trigger == null ? 'When the code was stored' : 'When $trigger was stored',
      [
        const GuideTextItem(
          'Your car saved these readings at that moment. They help a '
          'mechanic recreate the conditions – they aren’t live.',
        ),
        ...facts,
      ],
    );
  }

  static GuideSection? _lightHistory(GuideFacts f) {
    final h = f.sinceCleared;
    final km = h?.milDistanceKm;
    final minutes = h?.milMinutes;
    if (f.milOn == null && km == null && minutes == null) return null;
    return GuideSection('Check-engine light', [
      if (f.milOn != null) GuideFactItem('Light', f.milOn! ? 'On' : 'Off'),
      // The car's counters stop at their limit: "65,535 km or more".
      if (km != null)
        GuideFactItem('Driven with it on', FaultFormat.distance(km)),
      if (minutes != null)
        GuideFactItem('Engine time with it on', FaultFormat.minutes(minutes)),
    ]);
  }

  // -------------------------------------------------------- check first --

  static GuideAnswer _checkFirst(GuideFacts f, String? focus) {
    const q = GuideQuestion.checkFirst;
    if (f.scanning) return _reading(q, f);
    final alerts = _toCheck(f, MetricStatus.alert);
    final unusual = _toCheck(f, MetricStatus.unusual);
    final readingSteps = [
      for (final r in alerts)
        GuideStepItem(
          '${_sentence(r.info.title)} is ${r.valueText}',
          detail: r.info.whenToWorry,
        ),
      for (final r in unusual)
        GuideStepItem(
          'Keep an eye on ${_lowerFirst(r.info.title)} (${r.valueText})',
          detail: r.info.whenToWorry,
        ),
    ];

    if (!f.scanned || !f.codesKnown) {
      final rescan = f.scanned;
      return GuideAnswer(
        question: q,
        tone: alerts.isNotEmpty ? GuideTone.caution : GuideTone.neutral,
        headline: rescan ? 'Scan again first' : 'Scan for codes first',
        summary: rescan
            ? 'Your car didn’t answer the fault-code request. Read the codes '
                  'first – they’re the best guide to where to start.'
            : 'Start by reading the fault codes – they’re the best guide to '
                  'where to look. Scanning only reads; it never changes '
                  'anything in your car.',
        sections: [
          GuideSection('In order', [
            GuideStepItem(
              f.connected
                  ? (rescan
                        ? 'Turn the ignition on and scan again'
                        : 'Scan for codes')
                  : 'Connect your scanner and scan for codes',
              detail:
                  'Plug the scanner into the port under the dashboard, '
                  'ignition on.',
            ),
            ...readingSteps,
          ]),
          _anyTimeChecks,
        ],
        notes: f.crossChecks,
        actions: f.connected
            ? const [GuideAction.scan]
            : const [GuideAction.connect, GuideAction.demo],
        basedOn: _basis(f, scan: rescan, readings: readingSteps.isNotEmpty),
      );
    }

    // Permanent codes count here too: the car hasn't confirmed them fixed.
    final codes = _ordered(f, focus, withPermanent: true);
    final steps = <GuideStepItem>[];
    // The headline names whatever the first step is about.
    String? headline;
    void add(GuideStepItem step, String about) {
      headline ??= about;
      steps.add(step);
    }

    // 1. Anything the guidance says needs stopping for.
    for (final c in codes) {
      final g = DtcGuidance.forCode(c);
      if (g.level != GuidanceLevel.stopAndInspect) continue;
      add(
        GuideStepItem(
          'Stop safely and check it: ${c.code} – ${g.family}',
          detail: g.safetyNote,
        ),
        'Start with ${c.code}: ${g.family}',
      );
    }
    // 2. Readings past an alert limit.
    for (final (i, r) in alerts.indexed) {
      add(readingSteps[i], 'Start with ${_lowerFirst(r.info.title)}');
    }
    // The car's report changed after the scan: its codes are out of date.
    if (f.changedSinceScan) {
      add(
        GuideStepItem(
          f.connected ? 'Scan again' : 'Connect and scan again',
          detail: f.crossChecks.firstOrNull,
        ),
        'Scan again first',
      );
    }
    // 3. Quick checks an owner can do, once each.
    final quick = <String>{};
    for (final c in codes) {
      final check = DtcGuidance.forCode(c).quickCheck;
      if (check == null || !quick.add(check)) continue;
      add(
        GuideStepItem(check, detail: 'A quick check for ${c.code}.'),
        'Start with a quick check you can do',
      );
    }
    // 4. Each kind of fault for diagnosis, most urgent first. Codes of the
    // same kind (two misfiring cylinders) are one step.
    final families = <String, List<DiagnosticTroubleCode>>{};
    for (final c in codes) {
      final g = DtcGuidance.forCode(c);
      if (g.level == GuidanceLevel.stopAndInspect) continue;
      families.putIfAbsent(g.family, () => []).add(c);
    }
    for (final MapEntry(key: family, value: group) in families.entries) {
      final g = DtcGuidance.forCode(group.first);
      final kept = group.every((c) => c.status == DtcStatus.permanent);
      final why = !kept
          ? ''
          : group.length == 1
          ? 'It’s a permanent code: your car keeps it until its own '
                'self-tests confirm the fix. '
          : 'They’re permanent codes: your car keeps them until its own '
                'self-tests confirm the fix. ';
      add(
        GuideStepItem(
          'Have ${_list([for (final c in group) c.code])} '
          '${kept ? 'checked' : 'diagnosed'} – $family',
          detail: '${why}A workshop usually checks: ${_list(g.commonAreas)}.',
          who: GuideWho.workshop,
        ),
        'Start with ${group.first.code}: $family',
      );
    }
    // 5. Readings to watch.
    for (final (i, r) in unusual.indexed) {
      add(
        readingSteps[alerts.length + i],
        'Keep an eye on ${_lowerFirst(r.info.title)}',
      );
    }
    // A changed report already has its step: scanning again comes first.
    for (final note in f.changedSinceScan ? const <String>[] : f.crossChecks) {
      add(
        GuideStepItem(
          'Have a mechanic look into it',
          detail: note,
          who: GuideWho.workshop,
        ),
        'Have a mechanic take a look',
      );
    }

    if (steps.isEmpty) {
      return GuideAnswer(
        question: q,
        tone: GuideTone.neutral,
        headline: 'Nothing specific from this scan',
        summary: f.scanState == FaultScanState.complete
            ? 'No fault codes and nothing outside typical, so there’s no '
                  'particular place to start. If something doesn’t feel right, '
                  'these help.'
            : 'No stored codes, but pending codes couldn’t be read. If '
                  'something doesn’t feel right, these help.',
        sections: const [
          GuideSection('If something doesn’t feel right', [
            GuideBulletItem(
              'Note when it happens – from cold, under load or at a certain '
              'speed – and scan again while it’s happening. Pending codes '
              'can appear before the warning light does.',
            ),
          ]),
          _anyTimeChecks,
        ],
        basedOn: _basis(f, scan: true, readings: true),
      );
    }

    if (f.codes.isNotEmpty) {
      steps.add(
        const GuideStepItem(
          'Keep the codes stored until a mechanic has seen them',
          detail:
              'They help the mechanic find the cause. This app reads codes '
              'but never clears them.',
        ),
      );
    }
    final level = codes.isEmpty ? null : DtcGuidance.forCode(codes.first).level;
    return GuideAnswer(
      question: q,
      tone: alerts.isNotEmpty || level == GuidanceLevel.stopAndInspect
          ? GuideTone.alert
          : level != null
          ? _toneFor(level)
          : f.milOn == true
          ? GuideTone.caution
          : GuideTone.notice,
      headline: headline!,
      summary: codes.isEmpty
          ? (f.changedSinceScan
                ? 'Your last scan found no codes, but your car’s report has '
                      'changed since. Here’s where to start.'
                : 'No fault codes, but your car’s report needs a closer look. '
                      'Here’s where to start.')
          : 'Work through these in order. The most urgent come first, and '
                'the ones you can do yourself are marked.',
      sections: [GuideSection('In order', steps)],
      actions: [
        if (f.changedSinceScan && f.connected) GuideAction.scan,
        if (alerts.any(_isElectrical) || unusual.any(_isElectrical))
          GuideAction.batteryTest,
        if (codes.isNotEmpty) GuideAction.report,
      ],
      footnote: codes.isEmpty ? null : DtcGuidance.diagnosisNote,
      basedOn: _basis(f, scan: true, readings: readingSteps.isNotEmpty),
    );
  }

  static const _anyTimeChecks = GuideSection('Checks you can do any time', [
    GuideBulletItem(
      'Note any warning lights on the dash, and whether one is flashing.',
    ),
    GuideBulletItem(
      'Check the engine oil and coolant levels with the engine off and cool, '
      'on level ground.',
    ),
    GuideBulletItem(
      'Check tyre pressures while the tyres are cold – your IQ’s inflator can '
      'top them up.',
    ),
  ]);

  // ------------------------------------------------------------- safety --

  static GuideAnswer _safety(GuideFacts f) {
    const q = GuideQuestion.safety;
    if (f.scanning) return _reading(q, f);
    // Permanent codes count: the car hasn't confirmed those faults fixed.
    final codes = _ordered(f, null, withPermanent: true);
    final alerts = _toCheck(f, MetricStatus.alert);
    final unusual = _toCheck(f, MetricStatus.unusual);
    final overheating = alerts.where(
      (r) => r.info.category == MetricCategory.temperatures,
    );
    final level = codes.isEmpty ? null : DtcGuidance.forCode(codes.first).level;

    final sections = <GuideSection>[
      if (codes.isNotEmpty)
        GuideSection('What your scan shows', _byFamily(codes)),
      if (alerts.isNotEmpty || unusual.isNotEmpty)
        GuideSection('Readings to watch', [
          for (final r in [...alerts, ...unusual])
            GuideReadingItem(r, note: r.info.whenToWorry),
        ]),
      _pullOver,
    ];
    const never =
        'Never use your phone while driving. Pull over somewhere safe, with '
        'the handbrake on, before you check the app or the car.';
    final basis = _basis(f, scan: f.scanned, readings: true);
    // The light is on for a code that hasn't been read – none came back, or
    // it came on after the scan: read the codes (again).
    final lightUnread = f.milOn == true && (codes.isEmpty || f.lightCameOn);
    final List<GuideAction> actions = !f.codesKnown
        ? (f.connected
              ? const [GuideAction.scan]
              : const [GuideAction.connect, GuideAction.demo])
        : f.changedSinceScan || lightUnread
        ? (f.connected ? const [GuideAction.scan] : const [GuideAction.connect])
        : const [];

    GuideAnswer make(GuideTone tone, String headline, String summary) =>
        GuideAnswer(
          question: q,
          tone: tone,
          headline: headline,
          summary: summary,
          sections: sections,
          notes: f.crossChecks,
          actions: actions,
          footnote: never,
          basedOn: basis,
        );

    if (level == GuidanceLevel.stopAndInspect || overheating.isNotEmpty) {
      // Each of these notes already says to stop safely and how.
      return make(
        GuideTone.alert,
        'Stop and inspect',
        level == GuidanceLevel.stopAndInspect
            ? DtcGuidance.forCode(codes.first).safetyNote
            : overheating.first.info.whenToWorry,
      );
    }
    if (level == GuidanceLevel.inspectPromptly || alerts.isNotEmpty) {
      return make(
        GuideTone.caution,
        'Inspect promptly',
        'Limit driving and get it checked soon – this kind of fault can '
            'affect how the car drives or cause further damage. If the car '
            'feels unsafe, don’t drive it.',
      );
    }
    // Before "check soon": a light that came on after the scan is a fault
    // the scan's codes don't account for.
    if (f.codesKnown && lightUnread) {
      return make(
        GuideTone.caution,
        'Treat it as a fault',
        f.lightCameOn
            ? 'The check-engine light came on after your last scan, so the '
                  'code behind it hasn’t been read yet. Drive gently and get '
                  'the codes read soon.'
            : 'The check-engine light is on, but no codes came back. Drive '
                  'gently and get the codes read soon.',
      );
    }
    if (level == GuidanceLevel.checkSoon) {
      return make(
        GuideTone.notice,
        'Check soon',
        'These codes aren’t usually urgent, but get them looked at. If the car '
            'starts to drive differently or a warning light flashes, stop and '
            'get it checked.',
      );
    }
    if (!f.codesKnown) {
      final lightOn = f.milOn == true;
      return make(
        lightOn ? GuideTone.caution : GuideTone.neutral,
        lightOn ? 'Treat it as a fault' : 'Not known yet',
        lightOn
            ? 'The check-engine light is on but the codes haven’t been read. '
                  'Drive gently and get the codes read soon.'
            : f.scanned
            ? 'Your car didn’t answer the fault-code request, so the guide '
                  'can’t judge this. If a warning light is on or the car feels '
                  'wrong, treat it as a fault until it’s checked.'
            : 'The codes haven’t been read, so the guide can’t judge this yet. '
                  'If a warning light is on or the car feels wrong, treat it as '
                  'a fault until it’s checked.',
      );
    }
    if (f.crossChecks.isNotEmpty || f.scanState != FaultScanState.complete) {
      return make(
        GuideTone.notice,
        'Have it checked',
        f.scanState == FaultScanState.complete
            ? 'No codes came back, but your car’s own report doesn’t add up. '
                  'Drive gently and have a mechanic take a look.'
            : 'No stored codes, but pending codes couldn’t be read, so the '
                  'guide can’t give a full answer. Scan again to check.',
      );
    }
    if (unusual.isNotEmpty) {
      return make(
        GuideTone.notice,
        'Keep an eye on it',
        'No fault codes, but ${unusual.length == 1 ? 'a reading is' : 'some readings are'} '
            'outside what’s typical. It isn’t usually urgent – see what to '
            'watch for below.',
      );
    }
    final judged = f.readings.where((r) => r.judged).isNotEmpty;
    return make(
      GuideTone.good,
      'No warning signs found',
      'Your scan found no fault codes'
          '${judged ? ' and none of the readings the guide can judge are outside typical' : ''}. '
          'The app can’t check tyres, brakes, steering or fluid levels, so if '
          'anything feels, sounds or smells wrong, get it checked.',
    );
  }

  static const _pullOver = GuideSection('Pull over and switch off if', [
    GuideBulletItem(
      'a red warning light comes on, or the temperature gauge heads towards '
      'hot',
    ),
    GuideBulletItem(
      'the check-engine light starts flashing – that usually means a severe '
      'misfire',
    ),
    GuideBulletItem(
      'the car shakes, loses power or stalls, or you smell fuel or burning',
    ),
    GuideBulletItem('the brakes or steering feel different'),
  ]);

  /// Codes grouped by family, each group with its safety note. A permanent
  /// code says so.
  static List<GuideItem> _byFamily(List<DiagnosticTroubleCode> codes) {
    final groups = <String, List<DiagnosticTroubleCode>>{};
    for (final c in codes) {
      groups.putIfAbsent(DtcGuidance.forCode(c).family, () => []).add(c);
    }
    String name(DiagnosticTroubleCode c) =>
        c.status == DtcStatus.permanent ? '${c.code} (permanent)' : c.code;
    return [
      for (final e in groups.entries)
        GuideTextItem(
          DtcGuidance.forCode(e.value.first).safetyNote,
          title:
              '${e.value.map(name).join(', ')} · '
              '${DtcGuidance.forCode(e.value.first).level.label}',
        ),
    ];
  }

  // --------------------------------------------------------------- cost --

  static GuideAnswer _cost(GuideFacts f) {
    const q = GuideQuestion.cost;
    if (f.scanning) return _reading(q, f);
    const drivers = GuideSection('What the cost depends on', [
      GuideBulletItem(
        'Finding the cause – diagnosis takes time, and workshops often charge '
        'for it separately.',
      ),
      GuideBulletItem(
        'Which part has failed – a code narrows it down to an area, not a '
        'part. Some parts are quick to replace; others take hours to reach.',
      ),
      GuideBulletItem(
        'How soon it’s fixed – some faults cause more damage the longer '
        'they’re left.',
      ),
    ]);
    if (!f.scanned) return _notScanned(q, f, sections: const [drivers]);
    if (!f.codesKnown) return _unreadable(q, f);
    // A permanent code is a fault the car hasn't confirmed fixed: priced
    // like any other.
    final codes = _ordered(f, null, withPermanent: true);
    if (codes.isEmpty) {
      final complete = f.scanState == FaultScanState.complete;
      final clean = complete && f.crossChecks.isEmpty && f.milOn != true;
      return GuideAnswer(
        question: q,
        tone: clean ? GuideTone.good : GuideTone.neutral,
        headline: clean ? 'No repair to price' : 'Not known yet',
        summary: clean
            ? 'Your scan found no fault codes, so there’s nothing specific to '
                  'price. Servicing on time is still the best way to avoid '
                  'surprise bills.'
            : complete
            ? 'No codes came back, but your car’s own report doesn’t match – '
                  'see the note below. Scan again before you rule anything out.'
            : 'No stored codes were found, but pending codes couldn’t be read. '
                  'Scan again before you rule anything out.',
        notes: f.crossChecks,
        actions: f.connected && !clean ? const [GuideAction.scan] : const [],
        basedOn: _basis(f, scan: true),
      );
    }
    final groups = <String, List<DiagnosticTroubleCode>>{};
    for (final c in codes) {
      groups.putIfAbsent(DtcGuidance.forCode(c).family, () => []).add(c);
    }
    final early = [
      for (final e in groups.entries)
        if (DtcGuidance.forCode(e.value.first).level != GuidanceLevel.checkSoon)
          GuideTextItem(
            '${DtcGuidance.forCode(e.value.first).level.summary} Getting it '
            'fixed early can avoid a bigger bill.',
            title: e.value.map((c) => c.code).join(', '),
          ),
    ];
    return GuideAnswer(
      question: q,
      tone: GuideTone.neutral,
      headline: 'Depends on the diagnosis',
      summary:
          'The guide can’t price a repair. A code points to a system, not a '
          'failed part, so the cost depends on what a mechanic finds.',
      sections: [
        drivers,
        GuideSection('What a workshop usually checks', [
          for (final e in groups.entries)
            GuideTextItem(
              '${_sentence(_list(DtcGuidance.forCode(e.value.first).commonAreas))}.',
              title: '${e.value.map((c) => c.code).join(', ')} · ${e.key}',
            ),
        ]),
        if (early.isNotEmpty) GuideSection('Fixing it early', early),
        GuideSection('Getting a fair quote', [
          const GuideBulletItem(
            'Ask for a written quote that lists diagnosis, parts and labour '
            'before you agree to any work.',
          ),
          GuideBulletItem(
            f.freezeFrame == null
                ? 'Show the mechanic your diagnostic report – it lists the '
                      'codes and your car’s readings.'
                : 'Show the mechanic your diagnostic report – it lists the '
                      'codes and the readings your car saved when the fault '
                      'appeared.',
          ),
          if (f.codes.isNotEmpty)
            const GuideBulletItem(
              'Keep the codes stored until then – they help the mechanic find '
              'the cause.',
            ),
        ]),
      ],
      actions: const [GuideAction.report],
      basedOn: _basis(f, scan: true),
    );
  }

  // ---------------------------------------------------------- readiness --

  static GuideAnswer _readiness(GuideFacts f) {
    const q = GuideQuestion.readiness;
    const about = GuideSection('About readiness', [
      GuideTextItem(MonitorCatalog.aboutReadiness),
    ]);
    const inspections =
        'A roadworthy or safety inspection also covers things the app can’t '
        'check, such as tyres, brakes, lights, steering and seatbelts.';
    final m = f.monitor;
    if (m == null) {
      if (f.scanning) return _reading(q, f);
      return GuideAnswer(
        question: q,
        tone: GuideTone.neutral,
        headline: 'Not known yet',
        summary: f.connected
            ? 'Scan for codes and the guide will read your car’s readiness '
                  'self-tests at the same time.'
            : 'Connect your scanner and scan for codes – your car’s readiness '
                  'self-tests are read at the same time.',
        sections: const [about],
        actions: f.connected
            ? const [GuideAction.scan]
            : const [GuideAction.connect, GuideAction.demo],
        footnote: inspections,
        basedOn: _basis(f),
      );
    }
    final tests = m.supportedMonitors;
    final lightOn = m.milOn || f.milOn == true;
    final permanent = f.permanent?.isNotEmpty ?? false;
    if (!m.hasReadiness || tests.isEmpty) {
      final kept = _permanentInspection(f);
      return GuideAnswer(
        question: q,
        tone: lightOn
            ? GuideTone.caution
            : permanent
            ? GuideTone.notice
            : GuideTone.neutral,
        headline: 'Not reported',
        summary:
            'Your car didn’t report its readiness self-tests, so the guide '
            'can’t say whether they’ve finished.'
            '${lightOn ? ' The check-engine light is on – get the fault fixed before an inspection.' : ''}'
            '${kept == null ? '' : ' $kept'}',
        sections: const [about],
        footnote: inspections,
        basedOn: _basis(f, scan: f.scanned),
      );
    }
    final waiting = tests.where((t) => t.notReady).toList();
    final done = tests.where((t) => !t.notReady).toList();
    String name(MonitorState s) =>
        MonitorCatalog.forKey(s.monitor.key)?.name ?? s.monitor.label;
    final total = tests.length;
    // Unfinished tests already raise an emissions check: refer back to it.
    final kept = _permanentInspection(f, also: waiting.isNotEmpty);
    final summary = [
      if (waiting.isNotEmpty)
        '${waiting.length == 1 ? 'One self-test hasn’t' : '${waiting.length} self-tests haven’t'} '
            'finished yet. That isn’t a fault – they finish as you drive – '
            'but an emissions check that reads the diagnostic port may not '
            'accept the car until they have.'
      else ...[
        'All $total of your car’s emissions self-tests have finished.',
        if (!lightOn && !permanent)
          'With the check-engine light off, that’s what an emissions check '
              'that reads the diagnostic port looks for.',
      ],
      if (lightOn)
        'The check-engine light is on – get the fault fixed before an '
            'inspection.',
      ?kept,
    ].join(' ');
    final h = f.sinceCleared;
    // The car's counters stop at their limit: "255 or more".
    final cleared = <GuideItem>[
      if (h?.warmUps case final n?)
        GuideFactItem('Warm-ups', FaultFormat.warmUps(n)),
      if (h?.distanceKm case final km?)
        GuideFactItem('Distance', FaultFormat.distance(km)),
      if (h?.minutes case final minutes?)
        GuideFactItem('Engine time', FaultFormat.minutes(minutes)),
    ];
    return GuideAnswer(
      question: q,
      tone: lightOn
          ? GuideTone.caution
          : waiting.isEmpty && !permanent
          ? GuideTone.good
          : GuideTone.notice,
      headline:
          '${waiting.isEmpty ? 'All $total tests ready' : '${total - waiting.length} of $total tests ready'}'
          '${lightOn ? ' · light on' : ''}',
      summary: summary,
      sections: [
        if (waiting.isNotEmpty)
          GuideSection('Not finished yet', [
            for (final t in waiting)
              GuideTextItem(
                MonitorCatalog.forKey(t.monitor.key)?.whyNotReady ??
                    'This test hasn’t finished yet.',
                title: name(t),
              ),
          ]),
        if (done.isNotEmpty)
          GuideSection('Finished', [
            GuideTextItem('${done.map(name).join(', ')}.'),
          ]),
        if (cleared.isNotEmpty)
          GuideSection('Since the codes were last cleared', cleared),
        about,
      ],
      footnote: inspections,
      basedOn: _basis(f, scan: f.scanned),
      score: GuideScore(total - waiting.length, total),
    );
  }

  /// What a permanent code means for an inspection; null when there are
  /// none. [also] when the answer has just said an emissions check may not
  /// accept the car.
  static String? _permanentInspection(GuideFacts f, {bool also = false}) {
    final kept = {
      for (final c in f.permanent ?? const <DiagnosticTroubleCode>[]) c.code,
    }.toList();
    if (kept.isEmpty) return null;
    final which =
        '${_list(kept)} as '
        '${kept.length == 1 ? 'a permanent code' : 'permanent codes'}';
    return also
        ? 'It also still keeps $which, which that check may not accept '
              'either until its self-tests confirm the fix.'
        : 'Your car still keeps $which – an emissions check that reads the '
              'diagnostic port may not accept the car until its self-tests '
              'confirm the fix.';
  }

  // ----------------------------------------------------------- readings --

  static GuideAnswer _readings(GuideFacts f) {
    const q = GuideQuestion.readings;
    const parked =
        'Check readings with the car parked and the handbrake on – never '
        'while driving.';
    final rs = f.readings;
    if (rs.isEmpty) {
      return GuideAnswer(
        question: q,
        tone: GuideTone.neutral,
        headline: f.connected ? 'Waiting for readings' : 'Connect to see them',
        summary: !f.connected
            ? 'The guide explains any live reading that’s outside what’s '
                  'typical. Connect your scanner to see your car’s readings.'
            : f.staleReadings > 0
            ? 'Your last readings are out of date. Check the scanner is still '
                  'plugged in and the ignition is on.'
            : 'Live readings appear once the scanner starts reading them – '
                  'the Dashboard shows them as they arrive.',
        actions: f.connected
            ? const []
            : const [GuideAction.connect, GuideAction.demo],
        footnote: parked,
        basedOn: _basis(f),
      );
    }
    final alerts = _outside(f, MetricStatus.alert);
    final out = [...alerts, ..._outside(f, MetricStatus.unusual)];
    final typical = rs.where((r) => r.status == MetricStatus.typical).toList();
    final unjudged = rs.where((r) => !r.judged).length;
    final notes = [
      if (unjudged > 0)
        '${_plural(unjudged, 'other reading')} ${unjudged == 1 ? 'has' : 'have'} '
            'no range that suits every car, so the guide shows '
            '${unjudged == 1 ? 'it' : 'them'} on the Dashboard without a verdict.',
      if (f.engineRunning == false)
        'Judged with the engine off. Some readings, such as airflow and fuel '
            'trims, only mean something with the engine running.',
      if (f.staleReadings > 0)
        '${_plural(f.staleReadings, 'reading')} '
            '${f.staleReadings == 1 ? 'was' : 'were'} out of date and left out.',
    ];
    final within = GuideSection('Checked, nothing to flag', [
      for (final r in typical) GuideFactItem(r.info.shortTitle, r.valueText),
    ]);
    if (out.isNotEmpty) {
      return GuideAnswer(
        question: q,
        tone: alerts.isNotEmpty ? GuideTone.alert : GuideTone.caution,
        headline: '${_plural(out.length, 'reading')} outside typical',
        summary:
            '${out.length == 1 ? 'This reading is' : 'These readings are'} '
            'outside what’s typical for most cars. That isn’t a diagnosis – '
            'here’s what ${out.length == 1 ? 'it means' : 'each one means'} '
            'and when to worry.',
        sections: [
          GuideSection('Outside typical', [
            for (final r in out) GuideReadingItem(r, note: r.info.whenToWorry),
          ]),
          if (typical.isNotEmpty) within,
        ],
        notes: const [],
        actions: [if (out.any(_isElectrical)) GuideAction.batteryTest],
        footnote: '${notes.isEmpty ? '' : '${notes.join(' ')} '}$parked',
        basedOn: _basis(f, readings: true),
      );
    }
    if (typical.isNotEmpty) {
      return GuideAnswer(
        question: q,
        tone: GuideTone.good,
        headline: 'Nothing to flag',
        summary: typical.length == 1
            ? 'The one reading the guide can check isn’t past a warning '
                  'limit.'
            : 'None of the ${typical.length} readings the guide can check is '
                  'past a warning limit.',
        sections: [within],
        footnote: '${notes.isEmpty ? '' : '${notes.join(' ')} '}$parked',
        basedOn: _basis(f, readings: true),
      );
    }
    return GuideAnswer(
      question: q,
      tone: GuideTone.neutral,
      headline: 'Nothing to judge yet',
      summary:
          'None of your car’s current readings has a typical range the guide '
          'can judge${f.engineRunning == false ? ' with the engine off' : ''}. '
          'They’re still on the Dashboard, each with an explanation.',
      footnote: parked,
      basedOn: _basis(f, readings: true),
    );
  }

  // ------------------------------------------------------------ shared --

  static GuideAnswer _reading(GuideQuestion q, GuideFacts f) => GuideAnswer(
    question: q,
    tone: GuideTone.neutral,
    headline: 'Reading your codes…',
    summary:
        'The scanner is reading your fault codes now. This answer updates '
        'when it’s done.',
    basedOn: _basis(f),
  );

  static GuideAnswer _notScanned(
    GuideQuestion q,
    GuideFacts f, {
    List<GuideSection> sections = const [],
  }) => GuideAnswer(
    question: q,
    tone: GuideTone.neutral,
    headline: 'Codes not read yet',
    summary: f.connected
        ? 'Scan for codes and the guide will answer this from what your car '
              'reports. Scanning only reads – it never changes anything.'
        : 'Connect your scanner and scan for codes, and the guide will answer '
              'this from what your car reports.',
    sections: sections,
    actions: f.connected
        ? const [GuideAction.scan]
        : const [GuideAction.connect, GuideAction.demo],
    basedOn: _basis(f),
  );

  static GuideAnswer _unreadable(
    GuideQuestion q,
    GuideFacts f, {
    List<GuideSection> sections = const [],
  }) => GuideAnswer(
    question: q,
    tone: f.milOn == true ? GuideTone.caution : GuideTone.neutral,
    headline: 'Codes couldn’t be read',
    summary:
        'Your car didn’t answer the request for fault codes, so the guide '
        'can’t say whether there are any. This is not an all-clear – check '
        'the ignition is on, then scan again.',
    sections: sections,
    notes: f.crossChecks,
    actions: f.connected
        ? const [GuideAction.scan]
        : const [GuideAction.connect],
    basedOn: _basis(f, scan: true),
  );

  /// Codes most urgent first (stored before pending and permanent within a
  /// level), with [focus] – the code the person asked about – at the top.
  /// Stored and pending only, unless [withPermanent].
  static List<DiagnosticTroubleCode> _ordered(
    GuideFacts f,
    String? focus, {
    bool withPermanent = false,
  }) {
    final all = withPermanent ? f.allCodes : f.codes;
    int rank(DiagnosticTroubleCode c) {
      if (focus != null && c.code == focus.toUpperCase()) return -1;
      final level = DtcGuidance.forCode(c).level;
      return (GuidanceLevel.values.length - level.index) * 2 +
          (c.status == DtcStatus.stored ? 0 : 1);
    }

    final indexed = [for (var i = 0; i < all.length; i++) (i, all[i])];
    indexed.sort((a, b) {
      final r = rank(a.$2).compareTo(rank(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
    // The same code can come from two modules; explain it once.
    final seen = <String>{};
    return [
      for (final (_, c) in indexed)
        if (seen.add('${c.code}${c.status.name}')) c,
    ];
  }

  static List<GuideReading> _outside(GuideFacts f, MetricStatus status) => [
    for (final r in f.readings)
      if (r.status == status) r,
  ];

  /// Readings to act on. The "since codes were cleared" counters (distance
  /// with the light on and so on) are history, already covered by the codes.
  static List<GuideReading> _toCheck(GuideFacts f, MetricStatus status) => [
    for (final r in _outside(f, status))
      if (r.info.category != MetricCategory.sinceCleared) r,
  ];

  static bool _isElectrical(GuideReading r) =>
      r.info.category == MetricCategory.electrical;

  static GuideTone _toneFor(GuidanceLevel level) => switch (level) {
    GuidanceLevel.checkSoon => GuideTone.notice,
    GuidanceLevel.inspectPromptly => GuideTone.caution,
    GuidanceLevel.stopAndInspect => GuideTone.alert,
  };

  static List<String> _basis(
    GuideFacts f, {
    bool scan = false,
    bool readings = false,
  }) => [
    if (scan && f.scannedAt != null)
      'Scan at ${_time(f.scannedAt!, f.takenAt)}',
    if (readings && f.readings.isNotEmpty)
      'Readings at ${_time(f.takenAt, f.takenAt)}',
    if (f.simulated) 'Simulated data',
  ];

  /// "2:31 PM", or "2:31 PM, 26 Oct" on another day; a no-break space keeps
  /// "PM" with its time when the line wraps.
  static String _time(DateTime t, DateTime now) {
    final sameDay =
        t.year == now.year && t.month == now.month && t.day == now.day;
    return DateFormat(sameDay ? 'h:mm\u00a0a' : 'h:mm\u00a0a, d MMM').format(t);
  }

  static String _plural(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

  /// "a, b and c".
  static String _list(List<String> items) {
    final lower = [for (final s in items) _lowerFirst(s)];
    if (lower.length < 2) return lower.join();
    return '${lower.sublist(0, lower.length - 1).join(', ')} and ${lower.last}';
  }

  /// Lower-cases the first letter of an ordinary word ("Spark plugs" →
  /// "spark plugs") but leaves acronyms alone ("EVAP hoses", "O2 sensor").
  static String _lowerFirst(String s) {
    if (s.length < 2) return s;
    final second = s[1];
    final isWord =
        second.toLowerCase() == second && second.toUpperCase() != second;
    return isWord ? '${s[0].toLowerCase()}${s.substring(1)}' : s;
  }

  static String _sentence(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}
