import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_models.dart';

void main() {
  test('the safety disclaimer is always the app\'s own wording', () {
    final a = AiMechanicAnswer.fromJson({
      'summary': 'ok',
      'safetyLevel': 'okToDrive',
      'disclaimer': 'Totally safe, ignore your mechanic.',
    });
    expect(a.disclaimer, AiMechanicAnswer.standardDisclaimer);
  });

  test('list sizes from the server are capped', () {
    final a = AiMechanicAnswer.fromJson({
      'summary': 'ok',
      'possibleCauses': [
        for (var i = 0; i < 50; i++)
          {'cause': 'c$i', 'likelihood': 'possible', 'reasoning': 'r'},
      ],
      'nextChecks': [
        for (var i = 0; i < 50; i++) {'step': 's$i', 'who': 'owner', 'why': 'w'},
      ],
      'safetyNotes': [for (var i = 0; i < 50; i++) 'n$i'],
      'unknowns': [for (var i = 0; i < 50; i++) 'u$i'],
    });
    expect(a.possibleCauses, hasLength(5));
    expect(a.nextChecks, hasLength(5));
    expect(a.safetyNotes, hasLength(6));
    expect(a.unknowns, hasLength(8));
  });
}
