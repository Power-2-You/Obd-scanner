import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';

import 'customer_ui_support.dart';

/// "Register" is a promise that My Garage Hero knows about the product. It
/// is only true when the details reach the account (signed in, backup on);
/// otherwise they are saved on this phone, and the app says exactly that.
void main() {
  late UiKit kit;

  Future<void> start(WidgetTester tester, {bool backedUp = false}) async {
    useView(tester, height: 1800);
    kit = await UiKit.create();
    if (backedUp) {
      await kit.signIn(tester);
      await kit.h.backupOn();
    }
  }

  Future<void> saveTheIq(WidgetTester tester, String button) async {
    await tester.tap(find.text("Boost N' Inflate IQ").first);
    await tester.pump();
    final save = find.widgetWithText(FilledButton, button);
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  group('nothing reaches My Garage Hero (a guest, or backup off)', () {
    testWidgets('the nudge offers to save the details on this phone', (
      tester,
    ) async {
      await start(tester);
      await kit.mount(tester, listPage(const ProfileNudgeCard()));
      expect(find.text('Save your IQ’s details'), findsOneWidget);
      expect(find.textContaining('on this phone'), findsOneWidget);
      expect(find.textContaining('support is quick'), findsNothing);
      expect(
        find.textContaining(RegExp('regist', caseSensitive: false)),
        findsNothing,
      );
      await kit.finish(tester);
    });

    testWidgets('the form adds and saves, and says where', (tester) async {
      await start(tester);
      await kit.mount(tester, const RegisterProductScreen());
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Add a product'), findsOneWidget);
      expect(find.textContaining('on this phone'), findsWidgets);
      expect(find.textContaining('on file'), findsNothing);

      await saveTheIq(tester, 'Save product');
      expect(find.text('Saved'), findsOneWidget);
      expect(
        find.text(
          "Boost N' Inflate IQ is saved on this phone. You can change or "
          'remove it any time in Your profile.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp('regist', caseSensitive: false)),
        findsNothing,
      );
      await kit.finish(tester);
    });

    testWidgets('the profile lists products as added, not registered', (
      tester,
    ) async {
      await start(tester);
      await kit.mount(tester, const CustomerProfileScreen());
      await tester.scrollUntilVisible(
        find.text('No products added yet.'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Add a product'), findsOneWidget);

      await kit.repo.registerProduct(productName: 'My own charger');
      await tester.pump();
      expect(find.textContaining(RegExp(r'^Added \d')), findsOneWidget);
      expect(find.textContaining('Registered'), findsNothing);
      await kit.finish(tester);
    });
  });

  group('signed in with account backup on', () {
    testWidgets('the nudge and the form say register', (tester) async {
      await start(tester, backedUp: true);
      await kit.mount(tester, listPage(const ProfileNudgeCard()));
      expect(find.text('Register your IQ'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Register'), findsOneWidget);

      await kit.mount(tester, const RegisterProductScreen());
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Register a product'), findsOneWidget);
      await saveTheIq(tester, 'Register product');
      expect(find.text('Registered'), findsOneWidget);
      expect(find.textContaining('is on file'), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('turning backup off changes the wording at once', (
      tester,
    ) async {
      await start(tester, backedUp: true);
      await kit.mount(tester, listPage(const ProfileNudgeCard()));
      expect(find.text('Register your IQ'), findsOneWidget);

      await kit.h.consent.set(ConsentKind.cloudBackup, false);
      await tester.pump();
      expect(find.text('Register your IQ'), findsNothing);
      expect(find.text('Save your IQ’s details'), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('after the first real connection the offer says register', (
      tester,
    ) async {
      await start(tester, backedUp: true);
      await kit.mount(
        tester,
        const CustomerMoments(child: Scaffold(body: Text('Home'))),
      );
      kit.connection.update(ready: true, demo: false);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.text('Register it so your purchase details are on file?'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Register'), findsOneWidget);
      await kit.finish(tester);
    });
  });
}
