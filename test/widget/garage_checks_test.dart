import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_service.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_format.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_editor_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../vehicle/care_car_support.dart';
import 'app_flow_test.dart' show NoRadioGateway, settle, shutdown;
import 'garage_flow_test.dart' show bootGarage, openTab, seededGarageStore;

const _uteVin = 'MR0FB8CD3H0123456';
const _mazdaVin = 'JM0KF4W7A00123456';

/// A real scanner (a test double) plugged into a car, feeding the app's care
/// log in place of the app's own connection.
class _Scanner {
  _Scanner(AppServices s) : connection = TestConnection() {
    live = TestLive(connection);
    s.care.bindScanner(
      live: live,
      connection: connection,
      vehicles: s.vehicles,
    );
  }

  final TestConnection connection;
  late final TestLive live;

  /// Plugged into a car whose odometer reads [km] (and whose VIN, with
  /// [car], is that car's).
  void reads(double km, {VinCar? car}) {
    if (car == null) {
      connection.set(ConnectionPhase.ready);
    } else {
      connection.plugInto(car);
    }
    live.tick(km);
  }

  void dispose() => live.dispose();
}

Future<AppServices> _garage(
  WidgetTester tester, {
  MemoryDocumentStore? store,
}) async {
  final s = await bootGarage(tester, store ?? await seededGarageStore());
  await settle(tester, steps: 4);
  return s;
}

BuildContext _home(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first);

Future<void> _openVehicle(WidgetTester tester, String id) async {
  unawaited(VehicleDetailScreen.open(_home(tester), id));
  await settle(tester, steps: 10);
}

/// The seeded garage on a store that can be made unreadable or unwritable.
Future<TroubledStore> _troubled() async => TroubledStore.copy(
  await seededGarageStore(),
  const ['settings', 'vehicles', VehicleCareRepository.storageKey],
);

void main() {
  group('A car that may not be the vehicle in use is asked about', () {
    testWidgets('in the garage, and "Use" saves its odometer', (tester) async {
      final s = await _garage(tester);
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);
      // The ute was read at 132,878 km three hours ago: no drive since
      // explains 187,400 km.
      scanner.reads(187400);
      await openTab(tester, 'Garage');

      expect(find.text('Is this your Work ute?'), findsOneWidget);
      expect(
        find.textContaining('far more than the ${CareFormat.km(132878)}'),
        findsOneWidget,
      );
      expect(find.text(CareFormat.km(132878)), findsOneWidget);
      await tester.tap(find.text('Use ${CareFormat.km(187400)}'));
      await settle(tester, steps: 4);

      expect(find.text('Is this your Work ute?'), findsNothing);
      expect(s.care.profileFor('ute').odometerKm, 187400);
      expect(s.care.profileFor('ute').source, OdometerSource.readFromCar);
      expect(find.text(CareFormat.km(187400)), findsOneWidget);
    });

    testWidgets('"Not this car" saves nothing', (tester) async {
      final s = await _garage(tester);
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);
      scanner.reads(187400);
      await openTab(tester, 'Garage');
      await tester.tap(find.text('Not this car'));
      await settle(tester, steps: 4);

      expect(find.text('Is this your Work ute?'), findsNothing);
      expect(s.care.profileFor('ute').odometerKm, 132878.4);
      expect(find.text(CareFormat.km(132878)), findsOneWidget);
    });

    testWidgets('on the vehicle’s own page, not another vehicle’s', (
      tester,
    ) async {
      final s = await _garage(tester);
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);
      scanner.reads(187400);
      await _openVehicle(tester, 'ute');
      expect(find.text('Is this your Work ute?'), findsOneWidget);
      Navigator.of(_home(tester)).pop();
      await settle(tester, steps: 6);

      await _openVehicle(tester, 'mazda');
      expect(find.textContaining('Is this your'), findsNothing);
    });

    testWidgets('a car with another vehicle’s VIN offers to switch to it', (
      tester,
    ) async {
      final s = await _garage(tester);
      await s.vehicles.update(s.vehicles.byId('ute')!.copyWith(vin: _uteVin));
      await s.vehicles.update(
        s.vehicles.byId('mazda')!.copyWith(vin: _mazdaVin),
      );
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);
      scanner.reads(41300, car: VinCar(_mazdaVin));
      await openTab(tester, 'Garage');

      expect(find.text('This isn’t your Work ute'), findsOneWidget);
      expect(s.care.profileFor('ute').odometerKm, 132878.4);
      await tester.tap(find.text('Switch to 2021 Mazda CX-5 Maxx'));
      await settle(tester, steps: 4);

      expect(s.vehicles.active!.id, 'mazda');
      expect(s.care.profileFor('mazda').odometerKm, 41300);
      expect(s.care.profileFor('ute').odometerKm, 132878.4);
      expect(find.text('This isn’t your Work ute'), findsNothing);

      // Unplugging saves the reading straight away.
      scanner.connection.unplug();
      await settle(tester, steps: 2);
      final saved = VehicleCareRepository(s.store);
      await saved.load();
      expect(saved.profileFor('mazda').odometerKm, 41300);
    });

    testWidgets('an unknown VIN offers to add the car instead', (tester) async {
      final s = await _garage(tester);
      await s.vehicles.update(s.vehicles.byId('ute')!.copyWith(vin: _uteVin));
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);
      scanner.reads(187400, car: VinCar(_mazdaVin));
      await openTab(tester, 'Garage');

      expect(find.text('This isn’t your Work ute'), findsOneWidget);
      expect(find.textContaining('a different VIN'), findsOneWidget);
      await tester.tap(find.text('Add vehicle').first);
      await settle(tester, steps: 8);
      expect(find.byType(VehicleEditorScreen), findsOneWidget);
    });
  });

  testWidgets('the demo’s VIN is never offered as a real car’s', (
    tester,
  ) async {
    final s = await _garage(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    expect(s.connection.isReady && s.connection.isSimulated, isTrue);

    unawaited(VehicleEditorScreen.open(_home(tester)));
    await settle(tester, steps: 10);
    await tester.scrollUntilVisible(
      find.text(VehicleEditorScreen.demoVinNote),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text(VehicleEditorScreen.demoVinNote), findsOneWidget);
    expect(find.text('Read VIN from vehicle'), findsNothing);
    Navigator.of(tester.element(find.byType(VehicleEditorScreen))).pop();
    await settle(tester, steps: 6);
    await shutdown(tester, s);
  });

  testWidgets('a VIN read that fails after the editor was closed is let go '
      'quietly', (tester) async {
    // A real scanner whose car is slow to answer, then drops the link.
    final connection = TestConnection();
    final car = VinCar(
      null,
      hold: true,
      error: const TransportException(
        TransportFailure.disconnected,
        'The scanner disconnected.',
      ),
    );
    connection.plugInto(car);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectionController>.value(value: connection),
          ChangeNotifierProvider(
            create: (_) => VehicleRepository(MemoryDocumentStore()),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => VehicleEditorScreen.open(context),
                  child: const Text('Add vehicle'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add vehicle'));
    await tester.pumpAndSettle();
    final read = find.text('Read VIN from vehicle');
    await tester.scrollUntilVisible(
      read,
      200,
      scrollable: find
          .descendant(
            of: find.byType(VehicleEditorScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(read);
    await tester.pump();
    expect(car.reads, 1);

    // Closed while the car is still being asked.
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(VehicleEditorScreen), findsNothing);

    car.answer();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  group('Saved data that could not be read is said, calmly', () {
    testWidgets('a service history that would not open, until it does', (
      tester,
    ) async {
      final store = await _troubled();
      store.readErrors[VehicleCareRepository.storageKey] = StateError(
        'Operation not permitted',
      );
      final s = await _garage(tester, store: store);
      await openTab(tester, 'Garage');

      expect(find.text('Couldn’t open some saved data'), findsOneWidget);
      expect(
        find.textContaining('Your service history couldn’t be opened'),
        findsOneWidget,
      );
      expect(s.care.recordsFor('ute'), isEmpty);
      expect(store.writes, isNot(contains(VehicleCareRepository.storageKey)));

      store.readErrors.clear();
      await tester.tap(find.text('Try again'));
      await settle(tester, steps: 4);
      expect(find.text('Couldn’t open some saved data'), findsNothing);
      expect(s.care.recordsFor('ute'), hasLength(6));
    });

    testWidgets('records set aside are mentioned until put away', (
      tester,
    ) async {
      final store = await _troubled();
      final saved = await store.read(
        VehicleCareRepository.storageKey,
      ) as Map<String, dynamic>;
      await store.write(VehicleCareRepository.storageKey, {
        ...saved,
        'records': [...saved['records'] as List, 'unreadable'],
      });
      final s = await _garage(tester, store: store);
      await openTab(tester, 'Garage');
      expect(find.text('Some saved data was set aside'), findsOneWidget);
      expect(
        find.textContaining('Some service records couldn’t be read'),
        findsOneWidget,
      );

      await _openVehicle(tester, 'ute');
      expect(find.text('Some saved data was set aside'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await settle(tester, steps: 4);
      expect(find.text('Some saved data was set aside'), findsNothing);
      expect(s.care.recordsFor('ute'), hasLength(6));
    });
  });

  testWidgets('a garage that would not open is never saved over: adding a '
      'vehicle says it could not be saved', (tester) async {
    final store = await _troubled();
    store.readErrors['vehicles'] = StateError('Operation not permitted');
    final s = await _garage(tester, store: store);
    await openTab(tester, 'Garage');
    expect(
      find.textContaining('Your vehicles couldn’t be opened just now'),
      findsOneWidget,
    );

    unawaited(VehicleEditorScreen.open(_home(tester)));
    await settle(tester, steps: 10);
    await tester.enterText(find.widgetWithText(TextFormField, 'Make'), 'Kia');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Model'),
      'Sportage',
    );
    await tester.ensureVisible(find.text('Add to garage'));
    await tester.tap(find.text('Add to garage'));
    await settle(tester, steps: 6);

    expect(find.byType(VehicleEditorScreen), findsOneWidget);
    expect(
      find.text('Could not save on this phone. Please try again.'),
      findsOneWidget,
    );
    expect(store.writes, isNot(contains('vehicles')));
    expect(s.vehicles.vehicles, isEmpty);
    // The garage on the phone is as it was.
    store.readErrors.clear();
    final kept = await store.read('vehicles') as Map;
    expect([for (final v in kept['items'] as List) v['id']], ['ute', 'mazda']);
  });

  testWidgets('removing a vehicle whose records cannot be deleted says so, '
      'and they go the next time the app opens', (tester) async {
    final store = await _troubled();
    final s = await _garage(tester, store: store);
    await _openVehicle(tester, 'ute');
    await tester.scrollUntilVisible(
      find.text('Remove vehicle'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Remove vehicle'));
    await settle(tester, steps: 4);
    store.writeErrors[VehicleCareRepository.storageKey] = StateError(
      'disk full',
    );
    await tester.tap(find.text('Remove'));
    await settle(tester, steps: 8);

    expect(s.vehicles.byId('ute'), isNull);
    expect(
      find.text(
        'Its service history couldn’t be deleted yet – it will be removed '
        'next time the app opens.',
      ),
      findsOneWidget,
    );
    expect(
      (await store.read(VehicleCareRepository.storageKey) as Map)['records'],
      isNotEmpty,
    );

    // The next start finds records with no vehicle, and removes them.
    store.writeErrors.clear();
    final again = await AppServices.create(
      store: store,
      gateway: NoRadioGateway(),
      aiService: const UnconfiguredAiMechanicService(),
    );
    addTearDown(again.dispose);
    await tester.pump();
    expect(again.care.recordsFor('ute'), isEmpty);
    expect(again.care.remindersFor('ute'), isEmpty);
    expect(again.care.profileFor('mazda').odometerKm, 41250);
    final kept = await store.read(VehicleCareRepository.storageKey) as Map;
    expect(kept['records'], isEmpty);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the questions fit at ${(scale * 100).round()}% text on a '
        '320-point phone, with 44-point buttons', (tester) async {
      final store = await _troubled();
      final saved = await store.read(
        VehicleCareRepository.storageKey,
      ) as Map<String, dynamic>;
      await store.write(VehicleCareRepository.storageKey, {
        ...saved,
        'records': [...saved['records'] as List, 'unreadable'],
      });
      final s = await _garage(tester, store: store);
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await s.vehicles.update(s.vehicles.byId('ute')!.copyWith(vin: _uteVin));
      await s.vehicles.update(
        s.vehicles.byId('mazda')!.copyWith(vin: _mazdaVin),
      );
      final scanner = _Scanner(s);
      addTearDown(scanner.dispose);

      /// Scrolls to each button in turn (top to bottom): no overflow on the
      /// way, and each one is a full-size target.
      Future<void> fits(String where, List<String> buttons) async {
        for (final b in buttons) {
          final button = find.widgetWithText(TextButton, b);
          await tester.scrollUntilVisible(
            button,
            120,
            scrollable: find.byType(Scrollable).last,
          );
          await settle(tester, steps: 2);
          expect(tester.takeException(), isNull, reason: '$where: $b');
          final size = tester.getSize(button);
          expect(size.height, greaterThanOrEqualTo(44), reason: '$where: $b');
          expect(size.width, greaterThanOrEqualTo(44), reason: '$where: $b');
        }
      }

      // A car with no VIN answer and a reading no drive explains.
      scanner.reads(187400, car: VinCar(null));
      await openTab(tester, 'Garage');
      await fits('garage', [
        'OK',
        'Not this car',
        'Use ${CareFormat.km(187400)}',
      ]);
      final title = find.text('Is this your Work ute?');
      expect(title, findsOneWidget);
      expect(
        tester.getSemantics(title),
        isSemantics(label: 'Is this your Work ute?', isLiveRegion: true),
      );

      await _openVehicle(tester, 'ute');
      await fits('vehicle page', ['OK', 'Not this car']);
      Navigator.of(_home(tester)).pop();
      await settle(tester, steps: 6);

      // Now the Mazda, plugged in while the ute is in use.
      scanner.connection.unplug();
      scanner.reads(41300, car: VinCar(_mazdaVin));
      await settle(tester, steps: 4);
      await fits('garage, another car', [
        'Not now',
        'Switch to 2021 Mazda CX-5 Maxx',
      ]);
      expect(find.text('This isn’t your Work ute'), findsOneWidget);
      scanner.connection.unplug();
      await settle(tester, steps: 2);
    });
  }
}
