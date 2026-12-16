import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_thresholds.dart';

/// The Shop's "For your car" suggestion judges a battery voltage by the one
/// rule the dashboard uses ([VoltageLevel]): a jump starter is suggested
/// exactly when the dashboard calls the reading low, never otherwise.
void main() {
  late ShopController shop;

  setUpAll(() async {
    final feed = File('test/fixtures/products_fixture.json').readAsStringSync();
    shop = ShopController(
      service: StorefrontShopService(
        store: MemoryDocumentStore(),
        client: MockClient((_) async => http.Response(feed, 200)),
        loadBundled: () async => '{"products": []}',
      ),
      telemetry: Telemetry(log: DiagnosticLog()),
      opener: (_) async => true,
    );
    await shop.start();
    expect(shop.hasProducts, isTrue);
  });

  // 10.00–16.00 V in 0.05 V steps, built from whole hundredths so every step
  // lands on a rounding edge exactly as a real reading can.
  final volts = [for (var c = 1000; c <= 1600; c += 5) c / 100];

  for (final (name, rpm) in const [
    ('running', 800.0),
    ('engine off', 0.0),
    ('engine state unknown', null),
  ]) {
    test('$name: suggested exactly when the reading is low, at every '
        '0.05 V', () {
      final running = MetricCatalog.isEngineRunning(rpm);
      for (final v in volts) {
        final low = VoltageLevel.of(v, engineRunning: running).isLow;
        final picks = shop.recommend(batteryV: v, rpm: rpm);
        expect(picks.isNotEmpty, low, reason: '$v V');
        if (picks.isEmpty) continue;
        // Worded by the engine state and shown as the dashboard shows it.
        expect(picks.single.reason, contains(formatVolts(v)));
        expect(
          picks.single.reason,
          startsWith(running == true ? 'Charging reads' : 'Battery reads'),
        );
      }
    });
  }

  test('a voltage that isn’t a number suggests nothing', () {
    expect(shop.recommend(batteryV: double.nan, rpm: 0), isEmpty);
  });
}
