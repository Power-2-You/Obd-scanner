import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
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

  Future<void> saveTheScanner(WidgetTester tester, String button) async {
    await tester.tap(find.text('OBD2 scanner').first);
    await tester.pump();
    final save = find.widgetWithText(FilledButton, button);
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  group('nothing reaches My Garage Hero (a guest, or backup off)', () {
    testWidgets('Settings offers to keep the details on this phone', (
      tester,
    ) async {
      await start(tester);
      await kit.mount(tester, const AccountScreen());
      expect(find.text('Scanner warranty details'), findsOneWidget);
      expect(
        find.text('Keep the serial number and purchase date on this phone'),
        findsOneWidget,
      );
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

      await saveTheScanner(tester, 'Save product');
      expect(find.text('Saved'), findsOneWidget);
      expect(
        find.text(
          'OBD2 scanner is saved on this phone. You can change or remove it '
          'any time in Settings, under Your details.',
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
    testWidgets('Settings and the form say register', (tester) async {
      await start(tester, backedUp: true);
      await kit.mount(tester, const AccountScreen());
      expect(find.text('Register your scanner'), findsOneWidget);

      await kit.mount(tester, const RegisterProductScreen());
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Register a product'), findsOneWidget);
      await saveTheScanner(tester, 'Register product');
      expect(find.text('Registered'), findsOneWidget);
      expect(find.textContaining('is on file'), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('turning backup off changes the wording at once', (
      tester,
    ) async {
      await start(tester, backedUp: true);
      await kit.mount(tester, const AccountScreen());
      expect(find.text('Register your scanner'), findsOneWidget);

      await kit.h.consent.set(ConsentKind.cloudBackup, false);
      await tester.pump();
      expect(find.text('Register your scanner'), findsNothing);
      expect(find.text('Scanner warranty details'), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('the Settings row opens the form with the scanner chosen, and '
        'later the saved entry', (tester) async {
      await start(tester, backedUp: true);
      await kit.mount(tester, const AccountScreen());
      await tester.tap(find.text('Register your scanner'));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Register product');
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Registered'), findsOneWidget);
      expect(kit.repo.products.single.productName, 'OBD2 scanner');

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register your scanner'));
      await tester.pumpAndSettle();
      expect(find.text('Edit product'), findsOneWidget);
      await kit.finish(tester);
    });
  });
}
