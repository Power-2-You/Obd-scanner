import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/app_tab_bar.dart';

import 'app_flow_test.dart' show settle;

/// Taps the Live data tab. The app opens on Scan.
Future<void> openLiveData(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppTabBar),
      matching: find.text(HomeTabs.labels[HomeTabs.live]),
    ),
  );
  await settle(tester, steps: 4);
}
