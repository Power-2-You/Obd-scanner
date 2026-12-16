import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/shop/product_widgets.dart';

void main() {
  test('prices drop the cents only when there are none, at any price', () {
    expect(money(349), r'$349');
    expect(money(18), r'$18');
    expect(money(2), r'$2');
    expect(money(24.95), r'$24.95');
    expect(money(199.5), r'$199.50');
  });

  test('the product type reads in the app’s words, typo and all fixed', () {
    expect(
      productTypeLabel('Muti-function Jump Starter & Tyre Inflator'),
      'Jump starter & tyre inflator',
    );
    expect(productTypeLabel('Air freshener'), 'Air freshener');
    expect(productTypeLabel('  '), isNull);
  });
}
