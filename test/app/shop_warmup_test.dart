import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../transport/fake_ble.dart';

/// Counts every time the Shop goes to the phone's cache or the store.
class _CountingShop implements ShopService {
  int cachedCalls = 0;
  int fetches = 0;

  @override
  Future<Catalogue?> cached() async {
    cachedCalls++;
    return null;
  }

  @override
  Future<Catalogue> fetch() async {
    fetches++;
    return Catalogue(products: const [], fetchedAt: DateTime(2026));
  }
}

/// The app warms the Shop at launch only once onboarding is done, so
/// nothing is fetched from the store before the person has seen the app.
void main() {
  Future<(AppServices, _CountingShop)> boot({bool onboarded = false}) async {
    final shop = _CountingShop();
    final store = MemoryDocumentStore();
    if (onboarded) await store.write('settings', {'onboardingComplete': true});
    final s = await AppServices.create(
      store: store,
      gateway: FakeBleGateway(services: const []),
      shopService: shop,
    );
    addTearDown(s.dispose);
    return (s, shop);
  }

  test('a first launch fetches nothing until onboarding is done', () async {
    final (s, shop) = await boot();
    expect(s.settings.onboardingComplete, isFalse);
    s.warmShopAfterOnboarding();
    s.warmShopAfterOnboarding(); // asked twice: still waits once
    await pumpEventQueue();
    expect(shop.cachedCalls, 0);
    expect(shop.fetches, 0);

    await s.settings.completeOnboarding();
    await pumpEventQueue();
    expect(shop.cachedCalls, 1);
    expect(shop.fetches, 1);

    // Later settings changes don't start it again.
    await s.settings.setPinned('rpm', true);
    await pumpEventQueue();
    expect(shop.fetches, 1);
  });

  test('once onboarded, the Shop is warmed straight away', () async {
    final (s, shop) = await boot(onboarded: true);
    expect(s.settings.onboardingComplete, isTrue);
    s.warmShopAfterOnboarding();
    await pumpEventQueue();
    expect(shop.cachedCalls, 1);
    expect(shop.fetches, 1);
  });

  test('closing the app while waiting leaves nothing behind', () async {
    final shop = _CountingShop();
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: FakeBleGateway(services: const []),
      shopService: shop,
    );
    s.warmShopAfterOnboarding();
    s.dispose();
    await s.settings.completeOnboarding();
    await pumpEventQueue();
    expect(shop.fetches, 0);
  });
}
