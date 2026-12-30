import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/cockpit_card.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:provider/provider.dart';

import '../obd/test_support.dart' show NullGateway;
import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;

/// Live data on a link that can't keep up with the chosen rate.
class _SlowLink extends LiveDataController {
  _SlowLink(ConnectionController connection, {required this.reached})
    : super(
        connection: connection,
        settings: SettingsRepository(MemoryDocumentStore())
          ..pollingIntervalMs = 500,
        log: DiagnosticLog(),
      );

  final Duration? reached;

  @override
  Duration? get dialRefresh => reached;
}

void main() {
  setUpAll(loadScreenshotFonts);

  group('the rate the dials are really read at', () {
    test('is said only when clearly slower than the chosen rate', () {
      expect(PollingBar.reachedTenths(null, 500), isNull);
      expect(
        PollingBar.reachedTenths(const Duration(milliseconds: 620), 500),
        isNull,
      );
      expect(
        PollingBar.reachedTenths(const Duration(milliseconds: 880), 500),
        9,
      );
      expect(
        PollingBar.reachedTenths(const Duration(milliseconds: 2440), 1000),
        24,
      );
    });

    test('in the same words as the chosen rate', () {
      expect(PollingBar.rateLabel(500, null), 'Every 0.5s');
      expect(
        PollingBar.rateLabel(500, 9),
        'Every 0.5s · about every\u00a00.9s\u00a0here',
      );
      expect(
        PollingBar.rateLabel(1000, 20),
        'Every 1s · about every\u00a02s\u00a0here',
      );
      expect(
        PollingBar.rateLabel(2000, 31),
        'Every 2s · about every\u00a03.1s\u00a0here',
      );
    });
  });

  for (final (width, text) in [(393.0, 1.0), (320.0, 1.3), (320.0, 2.0)]) {
    testWidgets('on a slow link the bar says so in full at '
        '${(text * 100).round()}% text on a ${width.round()}-point phone', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = Size(width, 800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final log = DiagnosticLog();
      final connection = ConnectionController(
        gateway: NullGateway(),
        settings: SettingsRepository(MemoryDocumentStore()),
        log: log,
        telemetry: Telemetry(log: log),
      );
      final live =
          _SlowLink(connection, reached: const Duration(milliseconds: 900))
            ..polling = true
            ..lastUpdate = DateTime.now();
      final trip = TripComputer(
        source: live,
        read: live.freshValueByKey,
        sessionKey: () => null,
      );
      addTearDown(() {
        trip.dispose();
        live.dispose();
        connection.dispose();
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LiveDataController>.value(value: live),
            ChangeNotifierProvider<TripComputer>.value(value: trip),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                textScaler: TextScaler.linear(text),
              ),
              child: const Scaffold(
                body: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32),
                  child: Column(children: [PollingBar()]),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Every 0.5s · about every\u00a00.9s\u00a0here'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Every 0.5 seconds, about every 0.9 seconds here',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  }
}
