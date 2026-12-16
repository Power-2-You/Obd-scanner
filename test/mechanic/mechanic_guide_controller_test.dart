import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide_controller.dart';

void main() {
  test('a code asked about is handed over once, then cleared', () {
    final c = MechanicGuideController();
    var notified = 0;
    c.addListener(() => notified++);

    expect(c.takeCode(), isNull);
    c.askAbout('P0301');
    expect(notified, 1);
    expect(c.pendingCode, 'P0301');
    expect(c.takeCode(), 'P0301');
    expect(c.pendingCode, isNull);
    expect(c.takeCode(), isNull);
  });
}
