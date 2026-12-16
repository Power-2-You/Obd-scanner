import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

void main() {
  test('settings saved by a build that asked about an AI service still load, '
      'and the old key is not written back', () async {
    final store = MemoryDocumentStore();
    await store.write('settings', {
      'onboardingComplete': true,
      'aiDisclosureAccepted': true,
      'liveDataSafetySeen': true,
      'pollingIntervalMs': 500,
      'wifiHost': '10.0.0.2',
      'wifiPort': 35001,
      'dashboardPins': ['rpm', 'speed'],
    });

    final settings = SettingsRepository(store);
    await settings.load();
    expect(settings.loaded, isTrue);
    expect(settings.onboardingComplete, isTrue);
    expect(settings.liveDataSafetySeen, isTrue);
    expect(settings.pollingIntervalMs, 500);
    expect(settings.wifiHost, '10.0.0.2');
    expect(settings.wifiPort, 35001);
    expect(settings.dashboardPins, ['rpm', 'speed']);

    await settings.setPinned('coolant_temp', true);
    final saved = await store.read('settings') as Map;
    expect(saved.containsKey('aiDisclosureAccepted'), isFalse);
    expect(saved['onboardingComplete'], isTrue);
  });
}
