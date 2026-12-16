import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../widget/app_flow_test.dart' show NoRadioGateway;
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(AppServices, FakeCloud)> boot() async {
    final cloud = FakeCloud();
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      authService: FakeAuth(),
      cloudGateway: cloud,
    );
    addTearDown(s.dispose);
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux',
      year: 2019,
      vin: 'JTFHX1234567890AB',
      nickname: 'Toms ute',
    );
    return (s, cloud);
  }

  test('demo-scanner scans are never contributed, even with consent', () async {
    final (s, cloud) = await boot();
    await s.consent.set(ConsentKind.diagnosticContributions, true);
    await s.connection.connectSimulated(SimulationScenario.checkEngine);
    await s.faults.scan();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cloud.contributions, isEmpty);
    expect(s.contributor.buildRow(), isNull);
    await s.connection.disconnect();
  });

  test('payload (when built) has no VIN, nickname or ids', () async {
    final (s, _) = await boot();
    // Force the "real scan" branch by checking the shape via a live-looking
    // scan: simulate then flip the flag the contributor reads.
    await s.connection.connectSimulated(SimulationScenario.checkEngine);
    await s.faults.scan();
    s.faults.scannedSimulated = false; // pretend it was a real scanner
    final row = s.contributor.buildRow()!;
    final text = row.toString();
    expect(text, isNot(contains('JTFHX')));
    expect(text, isNot(contains('Toms')));
    expect(row.keys, isNot(contains('vin')));
    expect(row.keys, isNot(contains('install_id')));
    expect(row['make'], 'Toyota');
    expect(row['stored_codes'], contains('P0301'));
    await s.connection.disconnect();
  });

  test('a real scan is sent once, only with consent', () async {
    final (s, cloud) = await boot();
    await s.connection.connectSimulated(SimulationScenario.checkEngine);
    await s.faults.scan();
    s.faults.scannedSimulated = false;

    s.faults.notifyListeners(); // no consent -> nothing
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(cloud.contributions, isEmpty);

    await s.consent.set(ConsentKind.diagnosticContributions, true);
    s.faults.notifyListeners();
    s.faults.notifyListeners(); // duplicate notification must not double-send
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cloud.contributions, hasLength(1));
    await s.connection.disconnect();
  });
}
