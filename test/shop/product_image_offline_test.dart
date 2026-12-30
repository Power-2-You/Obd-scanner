import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/shop/product_widgets.dart';
import 'package:my_garage_hero_iq/presentation/widgets/brand.dart';
import 'package:my_garage_hero_iq/shop/product.dart';

void main() {
  testWidgets('offline, a product photo is a branded tile that says why', (
    tester,
  ) async {
    // Every network image fails, as on a first launch with no connection.
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 240,
            child: ProductImage(
              image: const ShopImage(url: 'https://example.invalid/a.png'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    expect(find.byType(MghMark), findsOneWidget);
    expect(find.text('Photo shows when you’re online'), findsOneWidget);
  });
}
