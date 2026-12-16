import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/presentation/account/consent_tiles.dart';
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../cloud/fakes.dart';
import '../widget/app_flow_test.dart' show FakeAi, NoRadioGateway;
import '../widget/customer_ui_support.dart' show useView;

void main() {
  Future<AppServices> boot({bool ai = false}) => AppServices.create(
    store: MemoryDocumentStore(),
    gateway: NoRadioGateway(),
    authService: FakeAuth(),
    cloudGateway: FakeCloud(),
    aiService: ai ? FakeAi() : null,
  );

  Widget app(AppServices s) => MultiProvider(
    providers: [
      Provider.value(value: s),
      ChangeNotifierProvider.value(value: s.consent),
      ChangeNotifierProvider.value(value: s.vehicles),
      ChangeNotifierProvider.value(value: s.history),
    ],
    child: MaterialApp(theme: AppTheme.dark(), home: const PrivacyScreen()),
  );

  Future<void> end(WidgetTester tester, AppServices s) async {
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  testWidgets('says plainly what stays here and what is sent', (tester) async {
    useView(tester, height: 2000);
    final s = await boot(ai: true);
    await tester.pumpWidget(app(s));
    await tester.pump();

    expect(find.textContaining('Nothing is sent anywhere'), findsNothing);
    expect(
      find.textContaining('only if you switch them on below'),
      findsOneWidget,
    );
    // The AI mechanic does send things, and the page says so.
    expect(find.textContaining('AI mechanic'), findsOneWidget);
    expect(find.textContaining('fault codes'), findsWidgets);
    expect(
      find.textContaining('never your VIN, name or email'),
      findsOneWidget,
    );
    await end(tester, s);
  });

  testWidgets('links to the privacy policy outside the app and keeps text '
      'readable', (tester) async {
    useView(tester, height: 2000);
    final s = await boot();
    final opened = <Uri>[];
    final before = LegalLinks.opener;
    LegalLinks.opener = (uri) async {
      opened.add(uri);
      return true;
    };
    addTearDown(() => LegalLinks.opener = before);
    await tester.pumpWidget(app(s));
    await tester.pump();

    // The link closes the page, below everything it summarises.
    await tester.scrollUntilVisible(
      find.text('Privacy policy'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Privacy policy'));
    await tester.pump();
    expect(opened.single, LegalLinks.privacy);
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      expect(t.style?.color, isNot(BrandColors.faint), reason: '${t.data}');
    }
    await end(tester, s);
  });

  testWidgets('the backup switch says what backup includes, for a signed-in '
      'person', (tester) async {
    useView(tester, height: 2000);
    final s = await boot();
    await s.account.signIn('tom@example.com', 'correct-horse');
    await tester.pumpWidget(app(s));
    await tester.pump();
    expect(find.text(ConsentCopy.backupBody), findsOneWidget);
    expect(find.textContaining('profile details'), findsOneWidget);
    final handle = tester.ensureSemantics();
    final node = tester.getSemantics(
      find.bySemanticsLabel(ConsentCopy.backupTitle),
    );
    expect(node.label, ConsentCopy.backupTitle);
    expect(node.hint, ConsentCopy.backupBody);
    handle.dispose();
    await end(tester, s);
  });

  testWidgets('without the AI mechanic, does not say anything goes to an AI', (
    tester,
  ) async {
    useView(tester, height: 2000);
    final s = await boot();
    await tester.pumpWidget(app(s));
    await tester.pump();
    expect(
      find.textContaining('only if you switch them on below'),
      findsOneWidget,
    );
    expect(find.textContaining('AI'), findsNothing);
    await end(tester, s);
  });

  testWidgets('an offline build says nothing is shared, and promises nothing', (
    tester,
  ) async {
    useView(tester, height: 2000);
    // No backend and no AI proxy: the likely first App Store build.
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
    );
    await tester.pumpWidget(app(s));
    await tester.pump();
    expect(
      find.text(PrivacyScreen.introFor(cloud: false, ai: false)),
      findsOneWidget,
    );
    expect(find.text('Sharing'), findsOneWidget);
    expect(find.text('Nothing is shared'), findsOneWidget);
    expect(find.text('Export my data'), findsOneWidget);
    for (final word in [
      'coming soon',
      'this build',
      'switch them on',
      'server',
      'Stop all sharing',
      'AI',
    ]) {
      expect(
        find.textContaining(RegExp(word, caseSensitive: false)),
        findsNothing,
        reason: word,
      );
    }
    expect(find.byType(Switch), findsNothing);
    await end(tester, s);
  });

  test('the opening paragraph only mentions what this build can send', () {
    final offline = PrivacyScreen.introFor(cloud: false, ai: false);
    expect(offline, contains('live on this phone'));
    expect(offline, contains('doesn’t collect analytics'));
    expect(offline, isNot(contains('AI')));
    final ai = PrivacyScreen.introFor(cloud: false, ai: true);
    expect(ai, contains('AI mechanic'));
    // Everything the AI service is sent, as onboarding words it.
    expect(ai, contains('the chat so far'));
    expect(ai, contains('readings'));
    expect(ai, contains('never your VIN, name or email'));
    expect(ai, isNot(contains('only thing sent')));
    final cloud = PrivacyScreen.introFor(cloud: true, ai: false);
    expect(cloud, contains('only if you switch them on below'));
    expect(cloud, isNot(contains('analytics or upload')));
  });

  group('Export my data', () {
    test(
      'includes the profile, the consent history and the email sign-up',
      () async {
        final s = await boot();
        await s.account.signIn('tom@example.com', 'correct-horse');
        await Future<void>.delayed(Duration.zero);
        await s.customer.updateDetails(
          firstName: 'Tom',
          phone: '0412 345 678',
          postcode: '4000',
        );
        await s.customer.saveAnswer('main_use', ['commute']);
        await s.customer.registerProduct(productName: 'IQ');
        await s.customer.setConsent(CommunicationKind.marketingEmail, true);
        await s.customer.recordLeadSubscribed(
          email: 'tom@example.com',
          source: 'shop',
          unsubscribeToken: 'SECRET-UNSUBSCRIBE-TOKEN',
        );

        final data = await PrivacyScreen.buildExport(s);
        final mine = (data['onThisPhone']! as Map)['customer']! as Map;
        final profile = mine['profile']! as Map;
        expect(profile['firstName'], 'Tom');
        expect(profile['phone'], '+61412345678');
        expect(profile['postcode'], '4000');
        expect((profile['answers']! as Map).keys, ['main_use']);
        expect(
          (profile['products']! as List).single,
          containsPair('productName', 'IQ'),
        );
        expect(
          (mine['consentHistory']! as List).single,
          containsPair('kind', 'marketing_email'),
        );
        expect(mine['emailSignUp'], containsPair('email', 'tom@example.com'));
        expect(data['account'], 'tom@example.com');
        expect((data['sharing']! as Map).keys, contains('cloudBackup'));

        // Nothing secret: no tokens, no account id, no keys.
        final text = jsonEncode(data);
        expect(text, isNot(contains('SECRET-UNSUBSCRIBE-TOKEN')));
        expect(text, isNot(contains('user-1')));
        expect(text.toLowerCase(), isNot(contains('token')));
        expect(text.toLowerCase(), isNot(contains('password')));
        expect(text, isNot(contains('apikey')));
        s.dispose();
      },
    );

    test('works for a guest with no account', () async {
      final s = await boot();
      await s.customer.updateDetails(firstName: 'Guest');
      final data = await PrivacyScreen.buildExport(s);
      expect(data['account'], isNull);
      expect(data['inYourAccount'], isEmpty);
      final mine = (data['onThisPhone']! as Map)['customer']! as Map;
      expect((mine['profile']! as Map)['firstName'], 'Guest');
      s.dispose();
    });

    test('a failing account export does not lose the rest', () async {
      final cloud = FakeCloud();
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
        authService: FakeAuth(),
        cloudGateway: cloud,
      );
      await s.account.signIn('tom@example.com', 'correct-horse');
      await s.customer.updateDetails(firstName: 'Tom');
      cloud.failing = true;
      final data = await PrivacyScreen.buildExport(s);
      final mine = (data['onThisPhone']! as Map)['customer']! as Map;
      expect((mine['profile']! as Map)['firstName'], 'Tom');
      s.dispose();
    });
  });

  test('vehicles and reports are still in the export', () async {
    final s = await boot();
    expect(s.vehicles, isA<VehicleRepository>());
    expect(s.history, isA<HistoryRepository>());
    final data = await PrivacyScreen.buildExport(s);
    final phone = data['onThisPhone']! as Map;
    expect(phone.keys, containsAll(['vehicles', 'reports', 'customer']));
    s.dispose();
  });
}
