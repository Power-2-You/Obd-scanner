import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/freeze_frame.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/faults/freeze_frame_card.dart';

import 'readiness_test.dart' show showCard;

/// A freeze frame from a car with two banks of cylinders names bank 1's
/// fuel trims as bank 1's, even when the frame holds only those.
void main() {
  final frame = FreezeFrame(
    triggerCode: 'P0171',
    values: const {Pids.rpm: 800, Pids.stftB1: 3.1, Pids.ltftB1: 14.1},
    readAt: DateTime(2026, 10, 26, 9),
  );

  testWidgets('a car with a second bank: bank 1 says so', (tester) async {
    await showCard(
      tester,
      FreezeFrameCard(frame: frame, code: 'P0171', twoBanks: true),
    );
    expect(find.text('Short-term fuel trim, bank 1'), findsOneWidget);
    expect(find.text('Long-term fuel trim, bank 1'), findsOneWidget);
  });

  testWidgets('a car with one bank: just the fuel trims', (tester) async {
    await showCard(tester, FreezeFrameCard(frame: frame, code: 'P0171'));
    expect(find.text('Short-term fuel trim'), findsOneWidget);
    expect(find.text('Long-term fuel trim'), findsOneWidget);
    expect(find.textContaining('bank 1'), findsNothing);
  });
}
