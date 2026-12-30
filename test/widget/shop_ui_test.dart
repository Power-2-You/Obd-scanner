import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/presentation/shop/shop_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'app_flow_test.dart' show NoRadioGateway;

class FakeShop implements ShopService {
  FakeShop([this.fail = false]);
  final bool fail;
  @override
  Future<Catalogue?> cached() async => null;
  @override
  Future<Catalogue> fetch() async {
    if (fail) throw const ShopException('Could not reach mygaragehero.com.');
    final j = jsonDecode(
      File('test/fixtures/products_fixture.json').readAsStringSync(),
    ) as Map;
    return Catalogue(
      products: [
        for (final p in j['products'] as List)
          ?Product.fromShopify(Map<String, dynamic>.from(p as Map)),
      ],
      fetchedAt: DateTime.now(),
    );
  }
}

void main() {
  Future<AppServices> boot(WidgetTester tester, ShopService shop) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      shopService: shop,
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s));
    await tester.pump(const Duration(milliseconds: 300));
    return s;
  }

  Future<void> end(WidgetTester tester, AppServices s) async {
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  testWidgets('the Shop shows live products, categories and the website note', (
    tester,
  ) async {
    final s = await boot(tester, FakeShop());
    unawaited(ShopScreen.open(tester.element(find.byType(Scaffold).first)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Jump starters'), findsOneWidget);
    expect(find.textContaining("Boost N' Inflate Pro"), findsWidgets);

    await tester.tap(find.text('Jump starters'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Bluetooth Car Charger'), findsNothing);
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -6000),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.textContaining('never handles payment details'),
      findsOneWidget,
    );
    await end(tester, s);
  });

  testWidgets('tapping a product opens the detail with a website buy button', (
    tester,
  ) async {
    final s = await boot(tester, FakeShop());
    unawaited(ShopScreen.open(tester.element(find.byType(Scaffold).first)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Jump starters'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text("Boost N' Inflate Pro").last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      find.textContaining(RegExp(r'^Buy for .* on our website$')),
      findsOneWidget,
    );
    expect(
      find.textContaining('never sees your payment details'),
      findsOneWidget,
    );
    await end(tester, s);
  });

  testWidgets('offline with no cache shows a friendly retry, not a crash', (
    tester,
  ) async {
    final s = await boot(tester, FakeShop(true));
    unawaited(ShopScreen.open(tester.element(find.byType(Scaffold).first)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('The shop didn’t load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await end(tester, s);
  });
}
