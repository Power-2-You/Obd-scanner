import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/customer/profile_questions.dart';

void main() {
  final t0 = DateTime(2026, 11, 2, 9);

  group('question bank', () {
    test('has seven questions with two to six plain options each', () {
      expect(ProfileQuestions.all, hasLength(7));
      final ids = ProfileQuestions.all.map((q) => q.id).toSet();
      expect(ids, hasLength(7));
      for (final q in ProfileQuestions.all) {
        expect(q.options.length, inInclusiveRange(2, 6), reason: q.id);
        expect(
          q.options.map((o) => o.id).toSet(),
          hasLength(q.options.length),
          reason: '${q.id} option ids are unique',
        );
        expect(q.title, isNot(contains('!')));
      }
    });

    test('the two multi-choice questions are worries and app wants', () {
      final multi = ProfileQuestions.all.where((q) => q.multi).map((q) => q.id);
      expect(multi, ['road_worries', 'app_wants']);
    });

    test('road worries cover the five named concerns', () {
      final q = ProfileQuestions.byId('road_worries')!;
      expect(q.options.map((o) => o.id), [
        'flat_battery',
        'flat_tyre',
        'breakdown',
        'repair_costs',
        'check_engine',
      ]);
    });

    test('clean() keeps known options, in order, one for single choice', () {
      final single = ProfileQuestions.byId('car_care')!;
      expect(single.clean(['workshop', 'diy', 'nope']), ['diy']);
      expect(single.clean(['nope']), isEmpty);
      final multi = ProfileQuestions.byId('road_worries')!;
      expect(multi.clean(['breakdown', 'flat_battery', 'x', 'breakdown']), [
        'flat_battery',
        'breakdown',
      ]);
    });
  });

  group('selection', () {
    test('asks the first question when nothing has been asked', () {
      final q = ProfileQuestions.next(answeredIds: const [], now: t0);
      expect(q!.id, 'main_use');
    });

    test('never more than one prompt in three days', () {
      final asked = t0;
      expect(
        ProfileQuestions.next(
          answeredIds: const [],
          lastPromptAt: asked,
          now: asked.add(const Duration(days: 2, hours: 23)),
        ),
        isNull,
      );
      expect(
        ProfileQuestions.next(
          answeredIds: const [],
          lastPromptAt: asked,
          now: asked.add(const Duration(days: 3)),
        ),
        isNotNull,
      );
    });

    test('a "Not now" waits seven days and the next question moves up', () {
      final snoozedAt = t0;
      final snoozed = {'main_use': snoozedAt.add(PromptCadence.snooze)};
      // Three days on, the cadence allows a prompt but not that question.
      final soon = ProfileQuestions.next(
        answeredIds: const [],
        snoozedUntil: snoozed,
        lastPromptAt: snoozedAt,
        now: snoozedAt.add(const Duration(days: 3)),
      );
      expect(soon!.id, 'car_care');
      // After a week it is eligible again, first in line.
      final later = ProfileQuestions.next(
        answeredIds: const [],
        snoozedUntil: snoozed,
        lastPromptAt: snoozedAt,
        now: snoozedAt.add(const Duration(days: 7)),
      );
      expect(later!.id, 'main_use');
    });

    test('answered questions never repeat, and it stops when all are done', () {
      final ids = ProfileQuestions.all.map((q) => q.id).toList();
      for (var i = 0; i < ids.length; i++) {
        final next = ProfileQuestions.next(answeredIds: ids.take(i), now: t0);
        expect(next!.id, ids[i]);
      }
      expect(ProfileQuestions.next(answeredIds: ids, now: t0), isNull);
      expect(ProfileQuestions.allAnswered(ids), isTrue);
      expect(ProfileQuestions.allAnswered(ids.take(6)), isFalse);
    });

    test('everything snoozed means nothing to ask yet', () {
      final until = t0.add(PromptCadence.snooze);
      final all = {for (final q in ProfileQuestions.all) q.id: until};
      expect(
        ProfileQuestions.next(
          answeredIds: const [],
          snoozedUntil: all,
          now: t0.add(const Duration(days: 4)),
        ),
        isNull,
      );
    });
  });
}
