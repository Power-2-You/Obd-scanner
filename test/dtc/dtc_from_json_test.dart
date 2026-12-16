import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';

void main() {
  test(
    'a stored code that is not a valid fault code is refused, not drawn',
    () {
      for (final bad in ['P01', '', 'X0301', 'p0301x']) {
        expect(
          () =>
              DiagnosticTroubleCode.fromJson({'code': bad, 'status': 'stored'}),
          throwsFormatException,
          reason: bad,
        );
      }
    },
  );

  test('a valid stored code still loads', () {
    final c = DiagnosticTroubleCode.fromJson({
      'code': 'P0301',
      'status': 'stored',
    });
    expect(c.code, 'P0301');
  });
}
