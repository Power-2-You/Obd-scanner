import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/connection_pill.dart';
import 'package:my_garage_hero_iq/presentation/widgets/tab_header.dart';

import '../support/simulator/simulated_transport.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;
import 'live_tab_support.dart';

/// The top of the Live data tab: its name, the scanner's state and the
/// account button, then quietly which car the readings are from.
void main() {
  Finder onTab(Finder f) =>
      find.descendant(of: find.byType(DashboardScreen), matching: f);

  testWidgets('the title is a heading with no hidden gesture into '
      'diagnostics (App Review guideline 2.3.1)', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    await openLiveData(tester);
    final title = find.descendant(
      of: onTab(find.byType(TabHeader)),
      matching: find.text('Live data'),
    );
    expect(title, findsOneWidget);
    expect(onTab(find.byType(ConnectionPill)), findsOneWidget);
    expect(onTab(find.byType(AccountButton)), findsOneWidget);

    await tester.longPress(title, warnIfMissed: false);
    await settle(tester, steps: 8);
    expect(find.byType(DeveloperScreen), findsNothing);
    final data = tester.getSemantics(title).getSemanticsData();
    expect(data.flagsCollection.isHeader, isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isFalse);
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('no car details until the car itself is connected', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux',
      year: 2019,
      nickname: 'Work ute',
    );
    await settle(tester, steps: 6);
    await openLiveData(tester);
    expect(onTab(find.text('Work ute')), findsNothing);
    expect(onTab(find.textContaining('Good ')), findsNothing);

    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    // The odometer is read once the faster readings are in.
    await settle(tester, steps: 60);
    expect(onTab(find.text('Work ute')), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Work ute\nPetrol, Odometer [\d,]+ km, Diagnostic bus CAN$'),
      ),
      findsOne,
    );
    await shutdown(tester, s);
    handle.dispose();
  });
}
