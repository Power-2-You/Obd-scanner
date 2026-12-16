import 'package:flutter/foundation.dart';

import '../core/config/app_config.dart';

/// One answer choice. [id] is what is stored and sent; [label] is what the
/// person reads.
@immutable
class QuestionOption {
  const QuestionOption(this.id, this.label);
  final String id;
  final String label;
}

/// A single, skippable profile question. Always shown one at a time.
@immutable
class ProfileQuestion {
  const ProfileQuestion({
    required this.id,
    required this.title,
    required this.options,
    this.hint,
    this.multi = false,
  });

  /// Stable key stored with the answer. Never rename a shipped id.
  final String id;
  final String title;

  /// Short helper line under the title, e.g. "Choose all that apply".
  final String? hint;
  final List<QuestionOption> options;

  /// True when more than one option can be chosen.
  final bool multi;

  bool hasOption(String optionId) => options.any((o) => o.id == optionId);

  String? labelFor(String optionId) {
    for (final o in options) {
      if (o.id == optionId) return o.label;
    }
    return null;
  }

  /// Keeps only known options, de-duplicated, in the order of [options]. A
  /// single-choice question keeps at most one value.
  List<String> clean(Iterable<String> values) {
    final wanted = values.toSet();
    final known = [
      for (final o in options)
        if (wanted.contains(o.id)) o.id,
    ];
    return multi || known.isEmpty ? known : [known.first];
  }
}

/// How often the app is allowed to ask. One rule set, used by the question
/// picker and by the profile nudge so they can never disagree.
abstract final class PromptCadence {
  /// At most one prompt in this window.
  static const minGap = Duration(days: 3);

  /// A "Not now" hides that step for this long.
  static const snooze = Duration(days: 7);

  /// Closing the nudge card hides it entirely for this long.
  static const dismiss = Duration(days: 14);

  static bool allowed(DateTime? lastPromptAt, DateTime now) =>
      lastPromptAt == null || now.difference(lastPromptAt) >= minGap;
}

/// The question bank: seven plain-English questions, each answerable in a tap
/// or two and each skippable.
abstract final class ProfileQuestions {
  static const all = <ProfileQuestion>[
    ProfileQuestion(
      id: 'main_use',
      title: 'What do you mainly use your car for?',
      options: [
        QuestionOption('commute', 'Daily commute'),
        QuestionOption('family', 'Family and errands'),
        QuestionOption('work', 'Work or trade'),
        QuestionOption('trips', 'Weekends and road trips'),
        QuestionOption('hobby', 'A hobby or project car'),
      ],
    ),
    ProfileQuestion(
      id: 'car_care',
      title: 'How do you look after your car?',
      options: [
        QuestionOption('diy', 'I do most of it myself'),
        QuestionOption('mix', 'A mix of DIY and workshop'),
        QuestionOption('workshop', 'I leave it to a workshop'),
      ],
    ),
    ProfileQuestion(
      id: 'road_worries',
      title: 'What worries you most on the road?',
      hint: 'Choose all that apply.',
      multi: true,
      options: [
        QuestionOption('flat_battery', 'A flat battery'),
        QuestionOption('flat_tyre', 'A flat tyre'),
        QuestionOption('breakdown', 'Breaking down'),
        QuestionOption('repair_costs', 'Repair costs'),
        QuestionOption('check_engine', 'A check-engine light'),
      ],
    ),
    ProfileQuestion(
      id: 'weekly_distance',
      title: 'How far do you drive in a typical week?',
      options: [
        QuestionOption('lt100', 'Under 100 km'),
        QuestionOption('100_250', '100 to 250 km'),
        QuestionOption('250_500', '250 to 500 km'),
        QuestionOption('gt500', 'More than 500 km'),
      ],
    ),
    ProfileQuestion(
      id: 'heard_about',
      title: 'How did you hear about My Garage Hero?',
      options: [
        QuestionOption('social', 'Social media'),
        QuestionOption('search', 'A web search'),
        QuestionOption('friend', 'Friend or family'),
        QuestionOption('retail', 'In a shop'),
        QuestionOption('other', 'Somewhere else'),
      ],
    ),
    ProfileQuestion(
      id: 'app_wants',
      title: 'What do you want from this app?',
      hint: 'Choose all that apply.',
      multi: true,
      options: [
        QuestionOption('understand_codes', 'Understand fault codes'),
        QuestionOption('live_data', 'See live engine data'),
        // Only a build with the AI proxy offers an AI; the stored id is the
        // same either way.
        QuestionOption(
          'ask_mechanic',
          AppConfig.aiProxyUrl == ''
              ? 'Ask the mechanic guide'
              : 'Ask the AI mechanic',
        ),
        QuestionOption('track_vehicles', 'Keep track of my vehicles'),
        QuestionOption('save_money', 'Save on repairs'),
      ],
    ),
    ProfileQuestion(
      id: 'vehicle_count',
      title: 'How many vehicles do you look after?',
      options: [
        QuestionOption('one', 'Just one'),
        QuestionOption('two', 'Two'),
        QuestionOption('three_four', 'Three or four'),
        QuestionOption('five_plus', 'Five or more'),
      ],
    ),
  ];

  static ProfileQuestion? byId(String id) {
    for (final q in all) {
      if (q.id == id) return q;
    }
    return null;
  }

  /// True once every question has been answered, so the app stops asking.
  static bool allAnswered(Iterable<String> answeredIds) {
    final answered = answeredIds.toSet();
    return all.every((q) => answered.contains(q.id));
  }

  /// The first question that has not been answered and is not snoozed,
  /// ignoring how recently the person was last asked.
  static ProfileQuestion? firstOpen({
    required Iterable<String> answeredIds,
    Map<String, DateTime> snoozedUntil = const {},
    required DateTime now,
  }) {
    final answered = answeredIds.toSet();
    for (final q in all) {
      if (answered.contains(q.id)) continue;
      final until = snoozedUntil[q.id];
      if (until != null && now.isBefore(until)) continue;
      return q;
    }
    return null;
  }

  /// The question to ask now, or null. Honours the whole cadence: nothing
  /// within [PromptCadence.minGap] of the last prompt, snoozed questions wait
  /// out [PromptCadence.snooze], answered questions never repeat.
  static ProfileQuestion? next({
    required Iterable<String> answeredIds,
    Map<String, DateTime> snoozedUntil = const {},
    DateTime? lastPromptAt,
    required DateTime now,
  }) {
    if (!PromptCadence.allowed(lastPromptAt, now)) return null;
    return firstOpen(
      answeredIds: answeredIds,
      snoozedUntil: snoozedUntil,
      now: now,
    );
  }
}
