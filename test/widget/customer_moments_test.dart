import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';

import 'customer_ui_support.dart';

void main() {
  late UiKit kit;

  const momentId = 'register_after_first_real_connect';

  Future<void> start(
    WidgetTester tester, {
    double width = 390,
    bool onboarded = true,
  }) async {
    useView(tester, width: width);
    kit = await UiKit.create(onboarded: onboarded);
  }

  Future<void> showShell(WidgetTester tester, {double textScale = 1}) =>
      kit.mount(
        tester,
        const CustomerMoments(child: Scaffold(body: Text('Home'))),
        textScale: textScale,
      );

  /// A real scanner finishes connecting, then the app has a moment to settle.
  Future<void> connectReal(WidgetTester tester) async {
    kit.connection.update(ready: true, demo: false);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  testWidgets('always shows its child, even with no providers at all', (
    tester,
  ) async {
    useView(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: CustomerMoments(child: Scaffold(body: Text('Home'))),
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offers to save the IQ once after the first real connection', (
    tester,
  ) async {
    await start(tester);
    await showShell(tester);
    expect(find.text('Your IQ is connected'), findsNothing);

    await connectReal(tester);

    expect(find.text('Your IQ is connected'), findsOneWidget);
    expect(
      find.text(
        'Save its serial number and purchase date on this phone? Handy for a '
        'warranty claim.',
      ),
      findsOneWidget,
    );
    final yes = tester.getSize(
      find.widgetWithText(FilledButton, 'Add details'),
    );
    final no = tester.getSize(find.widgetWithText(FilledButton, 'Not now'));
    expect(no, yes, reason: '"Not now" has the same weight as "Add details"');
    expect(kit.repo.hasSeenMoment(momentId), isTrue);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Your IQ is connected'), findsNothing);
    expect(find.text('Home'), findsOneWidget);

    // Connecting again later never asks a second time.
    kit.connection.update(ready: false);
    await connectReal(tester);
    kit.h.clock.advance(const Duration(days: 30));
    kit.connection.update(ready: false);
    await connectReal(tester);
    expect(find.text('Your IQ is connected'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('never for the demo scanner', (tester) async {
    await start(tester);
    await showShell(tester);

    kit.connection.update(ready: true, demo: true);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.text('Your IQ is connected'), findsNothing);
    expect(kit.repo.hasSeenMoment(momentId), isFalse);
    await kit.finish(tester);
  });

  testWidgets('never while onboarding is unfinished', (tester) async {
    await start(tester, onboarded: false);
    await showShell(tester);
    await connectReal(tester);
    expect(find.text('Your IQ is connected'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('not when a product is already registered', (tester) async {
    await start(tester);
    await kit.repo.registerProduct(productName: "Boost N' Inflate IQ");
    await showShell(tester);
    await connectReal(tester);
    expect(find.text('Your IQ is connected'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('not while the app is already being quiet', (tester) async {
    await start(tester);
    await kit.repo.dismissNudge();
    await showShell(tester);
    await connectReal(tester);
    expect(find.text('Your IQ is connected'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('waits for the connect screen to close before it speaks', (
    tester,
  ) async {
    await start(tester);
    await showShell(tester);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Connect screen')),
      ),
    );
    await tester.pumpAndSettle();

    await connectReal(tester);
    expect(find.text('Connect screen'), findsOneWidget);
    expect(find.text('Your IQ is connected'), findsNothing);

    navigator.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Your IQ is connected'), findsOneWidget);
    await kit.finish(tester);
  });

  testWidgets('Add details opens the form and counts it as coming from here', (
    tester,
  ) async {
    await start(tester);
    await showShell(tester);
    await connectReal(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Add details'));
    await tester.pumpAndSettle();
    expect(find.text('Add a product'), findsOneWidget);

    await tester.tap(find.text("Boost N' Inflate IQ").first);
    await tester.pump();
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Save product'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Built is not the same as on screen: the list builds a little ahead.
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Save product'),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save product'));
    await tester.pumpAndSettle();

    expect(find.text('Saved'), findsOneWidget);
    expect(find.textContaining('is saved on this phone'), findsOneWidget);
    expect(kit.repo.products.single.productName, "Boost N' Inflate IQ");
    final registered = kit.h.sink.events.singleWhere(
      (e) => e.name == 'product.registered',
    );
    expect(registered.props['source'], 'moment');
    await kit.finish(tester);
  });

  testWidgets('the sheet fits a small screen at 130% text', (tester) async {
    await start(tester, width: 320);
    await showShell(tester, textScale: 1.3);
    await connectReal(tester);
    expect(find.text('Your IQ is connected'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await kit.finish(tester);
  });
}
