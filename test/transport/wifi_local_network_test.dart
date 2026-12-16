import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/wifi/wifi_elm_transport.dart';

import '../widget/app_flow_test.dart' show NoRadioGateway;
import '../widget/shop_ui_test.dart' show FakeShop;

/// A Wi-Fi scanner that cannot be reached – as when iOS has been told not to
/// let the app find devices on the local network.
WifiElmTransport _unreachable() => WifiElmTransport(
  host: WifiElmTransport.defaultHost,
  port: WifiElmTransport.defaultPort,
  log: DiagnosticLog(),
  connector: (_, _, _) async =>
      throw const SocketException('No route to host (OS Error: 65)'),
);

Future<TransportException> _failure() async {
  try {
    await _unreachable().open();
  } on TransportException catch (e) {
    return e;
  }
  fail('the connection should have failed');
}

void main() {
  test('on an iPhone, a failed Wi-Fi connection also points to Local Network '
      'access', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final e = await _failure();
      expect(e.failure, TransportFailure.connectFailed);
      expect(
        e.userMessage,
        startsWith(
          'Could not reach a Wi-Fi scanner at 192.168.0.10, port 35000. Join '
          'the scanner\'s Wi-Fi network in Settings first.',
        ),
      );
      expect(
        e.userMessage,
        contains(
          'Settings › Privacy & Security › Local Network › Garage Hero IQ',
        ),
      );
      expect(e.detail, contains('No route to host'), reason: 'kept for logs');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('elsewhere it does not send people to an iPhone setting', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final e = await _failure();
      expect(e.userMessage, isNot(contains('Local Network')));
      expect(e.userMessage, contains('Join the scanner\'s Wi-Fi network'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('the link is left closed after a failure', () async {
    final t = _unreachable();
    await expectLater(t.open(), throwsA(isA<TransportException>()));
    expect(t.state, LinkState.disconnected);
  });

  testWidgets('on an iPhone the Wi-Fi sheet says to allow local network '
      'access', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      shopService: FakeShop(),
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await tester.pump(const Duration(milliseconds: 300));

    ConnectScreen.open(tester.element(find.byType(Scaffold).first));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    final wifi = find.text('Wi-Fi scanner (advanced)');
    await tester.ensureVisible(wifi);
    await tester.pump();
    await tester.tap(wifi);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Wi-Fi scanner'), findsOneWidget);
    expect(
      find.textContaining(
        'If iOS asks about finding devices on your local network, choose '
        'Allow.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Settings › Privacy & Security › Local Network'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
