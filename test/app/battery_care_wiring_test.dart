import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_intro.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/battery_test_section.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_format.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_editor_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_assessment.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:provider/provider.dart';

import '../widget/app_flow_test.dart' show NoRadioGateway, boot, settle;
import '../widget/garage_flow_test.dart' show openTab;

/// A battery test taken [daysAgo] days ago for [vehicleId].
BatteryTestResult result(
  String id, {
  String? vehicleId,
  int daysAgo = 3,
  bool simulated = false,
  double charging = 14.1,
}) => BatteryTestResult(
  id: id,
  testedAt: DateTime.now().subtract(Duration(days: daysAgo)),
  simulated: simulated,
  vehicleId: vehicleId,
  resting: const RestingReading(
    volts: 12.6,
    source: VoltageSource.port,
    samples: 12,
  ),
  crank: const CrankReading(
    lowest: 10.4,
    dipSeen: true,
    started: true,
    samples: 60,
  ),
  charging: ChargingReading(
    volts: charging,
    source: VoltageSource.port,
    samples: 40,
  ),
);

/// The app, onboarded, with two vehicles; the first is in use.
Future<(AppServices, String, String)> garage(WidgetTester tester) async {
  final s = await boot(tester);
  await s.settings.completeOnboarding();
  final ute = await s.vehicles.add(
    make: 'Toyota',
    model: 'HiLux',
    nickname: 'Work ute',
  );
  final mazda = await s.vehicles.add(make: 'Mazda', model: 'CX-5');
  await s.vehicles.setActive(ute.id);
  await settle(tester, steps: 6);
  return (s, ute.id, mazda.id);
}

Future<void> openVehicle(WidgetTester tester, String id) async {
  unawaited(
    VehicleDetailScreen.open(tester.element(find.byType(Scaffold).first), id),
  );
  await settle(tester, steps: 10);
}

Future<void> scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    250,
    scrollable: find.byType(Scrollable).last,
  );
  await settle(tester, steps: 3);
}

void main() {
  group('One battery test store for the whole app', () {
    test(
      'created and loaded with the other stores, disposed with them',
      () async {
        final disk = MemoryDocumentStore();
        await disk.write(BatteryTestStore.key, {
          'schemaVersion': BatteryTestStore.schemaVersion,
          'items': [result('kept', vehicleId: 'v1').toJson()],
        });
        final s = await AppServices.create(
          store: disk,
          gateway: NoRadioGateway(),
        );
        expect(s.batteryTests.loaded, isTrue);
        expect(s.batteryTests.all.single.id, 'kept');
        expect(s.care.loaded, isTrue);

        s.dispose();
        expect(() => s.batteryTests.addListener(() {}), throwsFlutterError);
        expect(() => s.care.addListener(() {}), throwsFlutterError);
      },
    );

    testWidgets('the app provides it, the battery screen uses it, and '
        'leaving the screen keeps it', (tester) async {
      final (s, ute, _) = await garage(tester);
      final app = tester.element(find.byType(MaterialApp));
      expect(
        Provider.of<BatteryTestStore>(app, listen: false),
        same(s.batteryTests),
      );

      await s.batteryTests.save(result('one', vehicleId: ute));
      unawaited(
        BatteryTestScreen.open(tester.element(find.byType(Scaffold).first)),
      );
      await settle(tester, steps: 8);
      final screen = tester.element(find.byType(BatteryIntroView));
      expect(
        Provider.of<BatteryTestController>(screen, listen: false).store,
        same(s.batteryTests),
      );
      await scrollTo(tester, find.text('Last test'));
      expect(find.text('Last test'), findsOneWidget);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(tester, steps: 8);
      // Still the app's, still working.
      expect(() => s.batteryTests.addListener(() {}), returnsNormally);
      await s.batteryTests.save(result('two', vehicleId: ute));
      expect(s.batteryTests.all, hasLength(2));
    });
  });

  group('The vehicle page shows the latest battery test', () {
    testWidgets('nothing at all when the vehicle has none', (tester) async {
      final (s, ute, mazda) = await garage(tester);
      await s.batteryTests.save(result('other', vehicleId: mazda));
      // Tall enough to lay out the whole page at once.
      tester.view.physicalSize = const Size(1179, 9000);
      await openVehicle(tester, ute);
      expect(find.text('Details'), findsOneWidget);
      expect(find.byType(LatestBatteryTestSection), findsOneWidget);
      expect(find.text('Battery & charging'), findsNothing);
      expect(find.textContaining('Last test ·'), findsNothing);
    });

    testWidgets('date and headline, labelled when simulated, updating as '
        'results are saved – and a tap opens the battery test', (tester) async {
      final (s, ute, _) = await garage(tester);
      final older = result('older', vehicleId: ute, daysAgo: 30);
      await s.batteryTests.save(older);
      await openVehicle(tester, ute);
      await scrollTo(tester, find.text('Battery & charging'));
      final olderHeadline = BatteryAssessment.summarise(older).headline;
      expect(find.text(olderHeadline), findsOneWidget);
      expect(
        find.text('Last test · ${CareFormat.date(older.testedAt)}'),
        findsOneWidget,
      );
      expect(find.text('Simulated'), findsNothing);

      // A newer (demo) result arrives: the page follows without reopening.
      final newer = result(
        'newer',
        vehicleId: ute,
        daysAgo: 1,
        simulated: true,
        charging: 12.6,
      );
      await s.batteryTests.save(newer);
      await settle(tester, steps: 4);
      final headline = BatteryAssessment.summarise(newer).headline;
      expect(headline, isNot(olderHeadline));
      expect(find.text(headline), findsOneWidget);
      expect(
        find.text('Last test · ${CareFormat.date(newer.testedAt)}'),
        findsOneWidget,
      );
      expect(find.text('Simulated'), findsOneWidget);

      final semantics = tester.ensureSemantics();
      final row = find
          .ancestor(
            of: find.text(headline),
            matching: find.byType(MergeSemantics),
          )
          .first;
      expect(
        tester.getSemantics(row),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(tester.getSemantics(row).label, contains(headline));
      expect(tester.getSemantics(row).label, contains('Simulated'));
      semantics.dispose();

      await tester.tap(find.text(headline));
      await settle(tester, steps: 10);
      expect(find.text('Test your battery and charging'), findsOneWidget);
    });

    testWidgets('for a vehicle not in use, it opens that result', (
      tester,
    ) async {
      final (s, _, mazda) = await garage(tester);
      final r = result('mazda', vehicleId: mazda);
      await s.batteryTests.save(r);
      await openVehicle(tester, mazda);
      final headline = BatteryAssessment.summarise(r).headline;
      await scrollTo(tester, find.text(headline));
      await tester.tap(find.text(headline));
      await settle(tester, steps: 10);
      expect(find.text('Battery test'), findsOneWidget);
      expect(find.text('Test your battery and charging'), findsNothing);
    });

    testWidgets('removing a vehicle removes its battery tests too', (
      tester,
    ) async {
      final (s, ute, mazda) = await garage(tester);
      await s.batteryTests.save(result('a', vehicleId: ute));
      await s.batteryTests.save(result('b', vehicleId: ute, daysAgo: 9));
      await s.batteryTests.save(result('c', vehicleId: mazda));
      await openVehicle(tester, ute);

      await scrollTo(tester, find.text('Remove vehicle'));
      await tester.tap(find.text('Remove vehicle'));
      await settle(tester, steps: 4);
      expect(
        find.textContaining('battery test results are deleted from this phone'),
        findsOneWidget,
      );
      await tester.tap(find.text('Remove'));
      await settle(tester, steps: 8);

      expect(s.vehicles.byId(ute), isNull);
      expect(s.batteryTests.list(ute), isEmpty);
      expect(s.batteryTests.list(mazda), hasLength(1), reason: 'untouched');
      // Gone from the phone, not only from memory.
      final again = BatteryTestStore(s.store);
      await again.load();
      expect(again.all.map((r) => r.id), ['c']);
    });

    testWidgets('fits at 200% text on a 320-point phone', (tester) async {
      final (s, ute, _) = await garage(tester);
      await s.batteryTests.save(result('a', vehicleId: ute, simulated: true));
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openVehicle(tester, ute);
      await scrollTo(tester, find.text('Simulated'));
      expect(tester.takeException(), isNull);
      final card = tester.getSize(
        find.descendant(
          of: find.byType(LatestBatteryTestSection),
          matching: find.byType(MergeSemantics),
        ),
      );
      expect(card.height, greaterThanOrEqualTo(44));
    });
  });

  group('Data & privacy covers the service log and battery tests', () {
    test('Export my data includes them, under onThisPhone', () async {
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
      );
      final v = await s.vehicles.add(make: 'Toyota', model: 'HiLux');
      await s.care.logService(
        vehicleId: v.id,
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 9, 1),
        odometerKm: 120000,
      );
      await s.batteryTests.save(result('bt', vehicleId: v.id));

      final data = await PrivacyScreen.buildExport(s);
      final phone = data['onThisPhone']! as Map;
      expect(
        phone.keys,
        containsAll(['vehicles', 'serviceHistory', 'batteryTests', 'reports']),
      );
      expect(
        jsonEncode(phone['serviceHistory']),
        jsonEncode(s.care.exportJson()),
      );
      final history = phone['serviceHistory']! as Map;
      expect((history['records']! as List), hasLength(1));
      final tests = phone['batteryTests']! as List;
      expect(tests.single, containsPair('id', 'bt'));
      // The whole export is plain JSON.
      expect(() => jsonEncode(data), returnsNormally);
      s.dispose();
    });

    test('an empty phone still lists them, as empty', () async {
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
      );
      final phone = (await PrivacyScreen.buildExport(s))['onThisPhone']! as Map;
      expect(phone['batteryTests'], isEmpty);
      expect(phone['serviceHistory'], isA<Map>());
      s.dispose();
    });

    test('the opening paragraph says what lives on this phone', () {
      for (final cloud in [false, true]) {
        for (final ai in [false, true]) {
          final intro = PrivacyScreen.introFor(cloud: cloud, ai: ai);
          expect(intro, contains('service history'));
          expect(intro, contains('battery test results'));
          expect(intro, contains('live on this phone'));
        }
      }
      expect(
        PrivacyScreen.onThisPhone(
          vehicles: 1,
          services: 3,
          batteryTests: 1,
          reports: 2,
        ),
        'On this phone: 1 vehicle, 3 service records, 1 battery test result, '
        '2 reports.',
      );
    });

    testWidgets('the screen counts them, and the export says it includes '
        'them', (tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
      );
      final v = await s.vehicles.add(make: 'Toyota', model: 'HiLux');
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider.value(value: s),
            ChangeNotifierProvider.value(value: s.consent),
            ChangeNotifierProvider.value(value: s.vehicles),
            ChangeNotifierProvider.value(value: s.history),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const PrivacyScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.textContaining('Vehicles, service history, battery tests'),
        findsOneWidget,
      );
      expect(
        find.text(
          'On this phone: 1 vehicle, 0 service records, 0 battery test '
          'results, 0 reports.',
        ),
        findsOneWidget,
      );

      // It follows the stores as they change.
      await s.batteryTests.save(result('bt', vehicleId: v.id));
      await s.care.logService(
        vehicleId: v.id,
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 9, 1),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text(
          'On this phone: 1 vehicle, 1 service record, 1 battery test '
          'result, 0 reports.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });
  });

  group('Garage wording in a build without the AI proxy', () {
    testWidgets('the empty garage talks about the mechanic guide, not an AI', (
      tester,
    ) async {
      final s = await boot(tester);
      await s.settings.completeOnboarding();
      await settle(tester, steps: 6);
      await openTab(tester, 'Garage');
      expect(
        find.text(
          'Save its make, model and engine so reports and the mechanic '
          'guide are about your car.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('AI mechanic'), findsNothing);
    });

    testWidgets('the vehicle in use says what it is used for', (tester) async {
      final (_, ute, _) = await garage(tester);
      await openVehicle(tester, ute);
      expect(
        find.text('Used for reports, battery tests and the mechanic guide.'),
        findsOneWidget,
      );
      expect(find.textContaining('AI'), findsNothing);
    });

    testWidgets('the VIN note makes no promise about an AI', (tester) async {
      await garage(tester);
      unawaited(
        VehicleEditorScreen.open(tester.element(find.byType(Scaffold).first)),
      );
      await settle(tester, steps: 10);
      await scrollTo(
        tester,
        find.textContaining('Your VIN is stored only on this phone'),
      );
      expect(
        find.text(
          'Your VIN is stored only on this phone and is hidden in shared '
          'reports and logs.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('AI mechanic'), findsNothing);
    });
  });
}
