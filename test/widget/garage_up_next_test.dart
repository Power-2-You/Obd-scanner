import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/presentation/garage/up_next_card.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import 'app_flow_test.dart' show settle;

class _Garage {
  _Garage(this.store)
    : vehicles = VehicleRepository(store),
      care = VehicleCareRepository(store);
  final MemoryDocumentStore store;
  final VehicleRepository vehicles;
  final VehicleCareRepository care;

  Future<void> load() => Future.wait([vehicles.load(), care.load()]);
}

Future<_Garage> _pump(WidgetTester tester, {MemoryDocumentStore? store}) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final g = _Garage(store ?? MemoryDocumentStore());
  await g.load();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: g.vehicles),
        ChangeNotifierProvider.value(value: g.care),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: _Dashboard()),
      ),
    ),
  );
  await settle(tester, steps: 4);
  return g;
}

class _Dashboard extends StatelessWidget {
  const _Dashboard();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(Space.screen),
    children: const [Text('Dashboard'), UpNextCard()],
  );
}

DateTime _inDays(int days) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days);
}

void main() {
  testWidgets('nothing at all without a vehicle, or without the garage', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Up next'), findsNothing);
    expect(find.text('Set up service reminders'), findsNothing);

    // A screen tested without the garage's providers still builds.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: _Dashboard()),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Up next'), findsNothing);
  });

  testWidgets('one calm prompt without reminders, and it can be put away', (
    tester,
  ) async {
    final store = MemoryDocumentStore();
    final g = await _pump(tester, store: store);
    final v = await g.vehicles.add(make: 'Mazda', model: 'CX-5', year: 2021);
    await settle(tester, steps: 4);

    expect(find.text('Set up service reminders'), findsOneWidget);
    expect(find.textContaining('2021 Mazda CX-5'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester, steps: 4);
    expect(find.text('Set up service reminders'), findsNothing);
    expect(find.text('Up next'), findsNothing);

    // Remembered on the phone.
    final again = VehicleCareRepository(store);
    await again.load();
    expect(again.isSetupPromptDismissed(v.id), isTrue);
  });

  testWidgets('setting up from the prompt adds the starter reminders', (
    tester,
  ) async {
    final g = await _pump(tester);
    final v = await g.vehicles.add(make: 'Toyota', model: 'Corolla');
    await settle(tester, steps: 4);

    await tester.tap(find.text('Set up'));
    await settle(tester, steps: 8);
    expect(find.text('Service reminders'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Add 3 reminders'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Add 3 reminders'));
    await settle(tester, steps: 8);

    expect(g.care.remindersFor(v.id).map((r) => r.type), [
      ServiceType.oilAndFilter,
      ServiceType.tyrePressure,
      ServiceType.registration,
    ]);
    expect(find.text('Up next'), findsOneWidget);
    expect(find.text('Oil and filter'), findsOneWidget);
    expect(find.text('Rego'), findsOneWidget);
    // Nothing is due yet because nothing says when: honestly "not set".
    expect(find.text('Not set'), findsNWidgets(3));
    expect(find.textContaining('Set when each is next due'), findsOneWidget);
  });

  testWidgets('the three most pressing reminders, most pressing first', (
    tester,
  ) async {
    final g = await _pump(tester);
    final v = await g.vehicles.add(make: 'Toyota', model: 'HiLux');
    await g.care.setOdometer(v.id, 132878);
    await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.brakes,
      dueDate: _inDays(150),
    );
    await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.oilAndFilter,
      dueDate: _inDays(200),
      dueOdometerKm: 133500,
    );
    await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.registration,
      dueDate: _inDays(-3),
    );
    await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.coolant,
      dueDate: _inDays(400),
    );
    final battery = await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.battery,
      dueDate: _inDays(-30),
    );
    await g.care.setReminderEnabled(battery.id, false);
    await settle(tester, steps: 6);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(find.text('Rego'), findsOneWidget);
    expect(find.text('Oil and filter'), findsOneWidget);
    expect(find.text('Brakes'), findsOneWidget);
    expect(find.text('Coolant'), findsNothing, reason: 'only three');
    expect(find.text('Battery'), findsNothing, reason: 'switched off');
    expect(top('Rego'), lessThan(top('Oil and filter')));
    expect(top('Oil and filter'), lessThan(top('Brakes')));
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Due soon'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Oil and filter\. Due soon\. 622')),
      findsOneWidget,
    );

    // A reminder opens for editing.
    await tester.tap(find.text('Brakes'));
    await settle(tester, steps: 8);
    expect(find.text('Save reminder'), findsOneWidget);
    expect(find.text('Next due – whichever comes first'), findsOneWidget);
  });

  testWidgets('with every reminder switched off it shows nothing', (
    tester,
  ) async {
    final g = await _pump(tester);
    final v = await g.vehicles.add(make: 'Toyota', model: 'HiLux');
    final r = await g.care.addReminder(
      vehicleId: v.id,
      type: ServiceType.registration,
      dueDate: _inDays(-3),
    );
    await g.care.setReminderEnabled(r.id, false);
    await settle(tester, steps: 4);
    expect(find.text('Up next'), findsNothing);
    expect(find.text('Set up service reminders'), findsNothing);
  });
}
