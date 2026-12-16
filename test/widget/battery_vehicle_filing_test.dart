import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import '../vehicle/care_car_support.dart';

/// A battery test is kept with the vehicle in use only while the car
/// plugged in may be that vehicle: one on another car is kept without a
/// vehicle, never filed under the wrong one.
void main() {
  const myVin = 'MR0FB8CD3H0123456';
  const otherVin = 'JTMBFREV10D012345';

  late VehicleRepository vehicles;
  late VehicleCareRepository care;
  late TestConnection connection;
  late TestLive live;

  setUp(() async {
    vehicles = VehicleRepository(MemoryDocumentStore());
    care = VehicleCareRepository(MemoryDocumentStore());
    await care.load();
    connection = TestConnection();
    live = TestLive(connection);
    care.bindScanner(live: live, connection: connection, vehicles: vehicles);
    await vehicles.add(make: 'Toyota', model: 'HiLux', vin: myVin);
  });

  tearDown(() {
    care.dispose();
    live.dispose();
  });

  /// Lets the car's VIN answer arrive.
  Future<void> answered() => Future<void>.delayed(Duration.zero);

  test('another car’s VIN: kept without a vehicle', () async {
    connection.plugInto(VinCar(otherVin));
    await answered();
    expect(care.carMatchFor(vehicles.active!.id), CarMatch.different);
    expect(BatteryTestScreen.vehicleFor(vehicles, care), isNull);
  });

  test('the same car: kept with it', () async {
    connection.plugInto(VinCar(myVin));
    await answered();
    expect(BatteryTestScreen.vehicleFor(vehicles, care), vehicles.active);
  });

  test(
    'nothing to tell by (the demo, or no VIN yet): the vehicle in use',
    () async {
      connection.plugInto(VinCar(null));
      await answered();
      expect(BatteryTestScreen.vehicleFor(vehicles, care), vehicles.active);
      expect(BatteryTestScreen.vehicleFor(vehicles, null), vehicles.active);
    },
  );
}
