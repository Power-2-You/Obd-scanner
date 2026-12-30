import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

import '../support/simulator/simulated_transport.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;
import 'live_tab_support.dart';

/// Tapping a reading filter must not drag the dashboard about: when the
/// chips sit mid-page the page stays put, and when they are pinned over the
/// readings the page goes to the top of the readings – and stays there, so
/// the chosen category starts right under the chips.
void main() {
  Future<AppServices> connect(WidgetTester tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await openLiveData(tester);
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue);
    return s;
  }

  final chips = find.descendant(
    of: find.byType(DashboardScreen),
    matching: find.byType(FilterChips<MetricCategory?>),
  );
  final chipRow = find.descendant(
    of: chips,
    matching: find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
    ),
  );

  ScrollPosition page(WidgetTester tester) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(DashboardScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        ),
      )
      .first
      .position;

  Future<void> scrollPage(WidgetTester tester, double offset) async {
    final p = page(tester);
    p.jumpTo(offset.clamp(p.minScrollExtent, p.maxScrollExtent));
    await settle(tester, steps: 3);
  }

  double barTop(WidgetTester tester) => tester.getTopLeft(chipRow).dy;

  /// Where the chips sit on the page: their top with the page scrolled to
  /// the start. Read as soon as they are built, before they pin.
  Future<double> chipsOnPage(WidgetTester tester) async {
    for (var offset = 0.0; offset < 6000; offset += 200) {
      await scrollPage(tester, offset);
      if (chipRow.evaluate().isNotEmpty) {
        return barTop(tester) + page(tester).pixels;
      }
    }
    fail('the filter chips were never built');
  }

  /// Taps [label]'s chip, first bringing it fully into the row's view by
  /// scrolling the row itself (never the page).
  Future<void> pick(WidgetTester tester, String label) async {
    final chip = find.descendant(of: chips, matching: find.text(label));
    final row = tester.state<ScrollableState>(chipRow).position;
    final rowBox = tester.getRect(chipRow);
    final box = tester.getRect(chip);
    if (box.left < rowBox.left || box.right > rowBox.right) {
      row.jumpTo(
        (row.pixels + box.left - rowBox.left - 40).clamp(
          0.0,
          row.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
    await tester.tap(chip);
    await settle(tester, steps: 8);
  }

  Finder header(String title) => find.descendant(
    of: find.byType(DashboardScreen),
    matching: find.byWidgetPredicate(
      (w) => w is SectionHeader && w.title == title,
    ),
  );

  testWidgets('chips mid-page: choosing one leaves the page where it was', (
    tester,
  ) async {
    final s = await connect(tester);
    // Put the chips 500 pt down the screen, clear of the top.
    final offset = await chipsOnPage(tester) - 500;
    await scrollPage(tester, offset);
    expect(barTop(tester), closeTo(500, 0.5));

    await pick(tester, 'Engine');
    expect(page(tester).pixels, closeTo(offset, 0.5));
    expect(barTop(tester), closeTo(500, 0.5));
    expect(header('Engine'), findsOneWidget);
    expect(header('Driving'), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('chips pinned over the readings: the page goes to the top of '
      'the readings, and the chosen category starts under the chips', (
    tester,
  ) async {
    final s = await connect(tester);
    final atRest = await chipsOnPage(tester);
    // Far down the readings, the chips pinned to the top of the screen.
    await scrollPage(tester, atRest + 3000);
    final pinned = barTop(tester);
    expect(pinned, lessThan(Space.l));
    // Where the page is when the chips first reach the top: the top of
    // the readings.
    final readingsTop = atRest - pinned;

    await pick(tester, 'Engine');
    final p = page(tester);
    expect(p.pixels, closeTo(math.min(readingsTop, p.maxScrollExtent), 0.5));
    // Not dragged back down the page: the chips stay at the top…
    expect(barTop(tester), closeTo(pinned, 0.5));
    // …and the engine readings start right under them.
    final chipsBottom = tester.getBottomLeft(chipRow).dy;
    final engine = tester.getTopLeft(header('Engine')).dy;
    expect(engine, greaterThanOrEqualTo(chipsBottom));
    expect(engine, lessThan(chipsBottom + 120));
    await shutdown(tester, s);
  });
}
