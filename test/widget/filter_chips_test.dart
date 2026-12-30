import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

/// Choosing a chip centres it in its own row. The page the row sits on must
/// not move: the dashboard and the Shop decide that for themselves.
void main() {
  const names = [
    'All',
    'Driving',
    'Engine',
    'Temperatures',
    'Fuel',
    'Air & throttle',
    'Battery & electrical',
    'Emissions',
  ];

  /// The chips 600 pt down a long page, on a 390-pt phone.
  Future<void> mount(WidgetTester tester, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    if (reduceMotion) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    var selected = 'All';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                const SizedBox(height: 600),
                FilterChips<String>(
                  options: [for (final n in names) FilterOption(n, n)],
                  selected: selected,
                  onSelected: (v) => setState(() => selected = v),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final rowFinder = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
  );

  ScrollPosition page(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      )
      .position;

  ScrollPosition row(WidgetTester tester) =>
      tester.state<ScrollableState>(rowFinder).position;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Scrolls the row so that half of [label]'s chip is past its left edge,
  /// and returns the part that still shows.
  Future<Rect> halfHidden(WidgetTester tester, String label) async {
    row(tester).jumpTo(0);
    await tester.pump();
    final rowBox = tester.getRect(rowFinder);
    final chip = tester.getRect(find.text(label));
    row(tester).jumpTo(chip.left - rowBox.left + chip.width / 2);
    await tester.pump();
    final shown = tester.getRect(find.text(label)).intersect(rowBox);
    expect(shown.width, greaterThan(0));
    expect(tester.getRect(find.text(label)).left, lessThan(rowBox.left));
    return shown;
  }

  testWidgets('a chosen chip is centred in its row; the page stays put', (
    tester,
  ) async {
    await mount(tester);
    page(tester).jumpTo(300);
    await tester.pump();

    final shown = await halfHidden(tester, 'Temperatures');
    await tester.tapAt(shown.center);
    await settle(tester);

    expect(page(tester).pixels, 300, reason: 'the page must not move');
    final rowBox = tester.getRect(rowFinder);
    final chip = tester.getRect(find.text('Temperatures'));
    expect(chip.left, greaterThanOrEqualTo(rowBox.left));
    expect(chip.right, lessThanOrEqualTo(rowBox.right));
    final atAnEnd =
        row(tester).pixels == row(tester).maxScrollExtent ||
        row(tester).pixels == 0;
    expect(
      (chip.center.dx - rowBox.center.dx).abs() < 2 || atAnEnd,
      isTrue,
      reason: 'chip centre ${chip.center.dx}, row centre ${rowBox.center.dx}',
    );
  });

  testWidgets('the page stays put wherever the row sits on it', (tester) async {
    await mount(tester);
    // The row near the bottom of the screen, where centring the chip on the
    // page would have pulled the page up.
    page(tester).jumpTo(0);
    await tester.pump();
    final shown = await halfHidden(tester, 'Fuel');
    await tester.tapAt(shown.center);
    await settle(tester);
    expect(page(tester).pixels, 0);
    expect(
      tester.getRect(find.text('Fuel')).left,
      greaterThanOrEqualTo(tester.getRect(rowFinder).left),
    );
  });

  testWidgets('under Reduce Motion the row jumps, and still only the row', (
    tester,
  ) async {
    await mount(tester, reduceMotion: true);
    page(tester).jumpTo(200);
    await tester.pump();
    final shown = await halfHidden(tester, 'Engine');
    final before = row(tester).pixels;
    await tester.tapAt(shown.center);
    await tester.pump();
    await tester.pump();
    final after = row(tester).pixels;
    expect(after, isNot(before));
    // One frame later the row is already where it ends up.
    await settle(tester);
    expect(row(tester).pixels, after);
    expect(page(tester).pixels, 200);
  });
}
