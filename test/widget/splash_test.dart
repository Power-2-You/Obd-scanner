import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/widgets/splash.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'app_flow_test.dart' show NoRadioGateway;

void main() {
  testWidgets('splash plays first, then dissolves into onboarding', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
    );
    await tester.pumpWidget(MghApp(services: s));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MghSplash), findsOneWidget);
    expect(find.text('Your IQ just got smarter.'), findsNothing);

    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(MghSplash), findsNothing);
    expect(find.text('Your IQ just got smarter.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('tapping skips the splash immediately', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
    );
    await tester.pumpWidget(MghApp(services: s));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(MghSplash));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(MghSplash), findsNothing);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
}
