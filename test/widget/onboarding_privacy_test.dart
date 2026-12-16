import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/presentation/onboarding/onboarding_pages.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';
import 'app_flow_test.dart' show NoRadioGateway;

void main() {
  Future<AppServices> boot(WidgetTester tester, {required bool cloud}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      authService: cloud ? FakeAuth() : null,
      cloudGateway: cloud ? FakeCloud() : null,
    );
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await tester.pump(const Duration(milliseconds: 300));
    return s;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> toPrivacyPage(WidgetTester tester) async {
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Continue'));
      await settle(tester);
    }
  }

  Future<void> end(WidgetTester tester, AppServices s) async {
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  testWidgets('privacy page: switches start OFF and only change on tap', (
    tester,
  ) async {
    final s = await boot(tester, cloud: true);
    await toPrivacyPage(tester);

    expect(find.text('Your data, your call.'), findsOneWidget);
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches, hasLength(2));
    expect(switches.every((w) => !w.value), isTrue);
    expect(s.consent.allows(ConsentKind.usageAnalytics), isFalse);

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(s.consent.allows(ConsentKind.usageAnalytics), isTrue);
    expect(s.consent.allows(ConsentKind.diagnosticContributions), isFalse);
    await end(tester, s);
  });

  testWidgets('with no backend, the page says what does and does not leave '
      'the phone', (tester) async {
    final s = await boot(tester, cloud: false);
    await toPrivacyPage(tester);
    expect(find.byType(Switch), findsNothing);
    // This test build has no AI proxy: the offline wording.
    expect(find.text(PrivacyPage.offlineNote), findsOneWidget);
    // The shop does fetch products, so no absolute "nothing is sent".
    expect(find.textContaining('Nothing is sent anywhere'), findsNothing);
    await end(tester, s);
  });

  test('the offline wording promises nothing the app does not keep', () {
    const note = PrivacyPage.offlineNote;
    expect(note, contains('never sends anything about you or your car'));
    // The one thing it does fetch is named.
    expect(note, contains('Shop tab'));
    expect(note, contains('mygaragehero.com'));
    expect(note, isNot(contains('Nothing is sent anywhere')));
    expect(note, isNot(contains('keeps everything')));
  });

  test('the AI-build wording names everything the AI request carries', () {
    // AppConfig.aiConfigured is fixed when the app is compiled, so the
    // wording is checked directly rather than on the page.
    const note = PrivacyPage.aiNote;
    expect(note, isNot(contains('only thing sent')));
    for (final part in [
      'your question',
      'the chat so far',
      'make, model, year and engine',
      'fault codes',
      'readings',
      'AI service',
      'never your VIN, name or email',
    ]) {
      expect(note, contains(part), reason: part);
    }
  });

  testWidgets('with Reduce Motion the pages change at once, and the demo '
      'still connects', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = await boot(tester, cloud: false);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Continue'));
      await tester.pump();
    }
    expect(find.text('Allow Bluetooth'), findsOneWidget);
    await tester.tap(find.text('Connect My IQ'));
    await settle(tester);
    await tester.tap(find.text('Try the demo IQ'));
    await settle(tester);
    await tester.tap(find.text('Healthy car – short drive'));
    for (var i = 0; i < 5; i++) {
      await settle(tester);
    }
    expect(find.text('Demo scanner connected'), findsOneWidget);
    s.live.stop();
    unawaited(s.connection.disconnect());
    await settle(tester);
    await end(tester, s);
  });

  testWidgets('the old "VIN stays on your phone" promise is still true', (
    tester,
  ) async {
    final s = await boot(tester, cloud: true);
    await tester.tap(find.text('Skip intro'));
    await settle(tester);
    expect(find.textContaining('VIN is never uploaded'), findsOneWidget);
    await end(tester, s);
  });
}
