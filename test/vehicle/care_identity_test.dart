import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import 'care_car_support.dart';

/// The odometer a scanner reads is saved to the vehicle in use only once the
/// car plugged in is known to be that vehicle – so a used car being looked
/// at never overwrites your own car's record.
void main() {
  late CareCountingStore store;
  late VehicleRepository vehicles;
  late VehicleCareRepository care;
  late TestConnection connection;
  late TestLive live;
  var now = DateTime(2026, 10, 26, 8);

  const hiluxVin = 'MR0FB8CD3H0123456';
  const usedCarVin = 'JTMBFREV10D012345';

  Future<String> addVehicle(String model, {String? vin}) async =>
      (await vehicles.add(make: 'Toyota', model: model, vin: vin)).id;

  setUp(() async {
    now = DateTime(2026, 10, 26, 8);
    store = CareCountingStore();
    vehicles = VehicleRepository(MemoryDocumentStore());
    care = VehicleCareRepository(
      store,
      clock: () => now,
      odometerSaveDelay: const Duration(milliseconds: 20),
    );
    await care.load();
    connection = TestConnection();
    live = TestLive(connection);
    care.bindScanner(live: live, connection: connection, vehicles: vehicles);
  });

  tearDown(() {
    care.dispose();
    live.dispose();
  });

  /// Lets a pending VIN answer arrive.
  Future<void> answered() => Future<void>.delayed(Duration.zero);

  /// What another start of the app would read from the phone.
  Future<VehicleCareRepository> reread() async {
    final again = VehicleCareRepository(store);
    await again.load();
    return again;
  }

  group('With a VIN saved, the car’s VIN decides', () {
    test('a matching VIN: the reading is kept straight away', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      final car = VinCar(hiluxVin);
      connection.plugInto(car);
      live.tick(48213.4);
      await answered();

      expect(car.reads, 1);
      final p = care.profileFor(hilux);
      expect(p.odometerKm, 48213.4);
      expect(p.source, OdometerSource.readFromCar);
      expect(care.carCheck, isNull);
      // Read once per connection, not every polling cycle.
      live.tick(48213.6);
      await answered();
      expect(car.reads, 1);
      expect(care.profileFor(hilux).odometerKm, 48213.6);
    });

    test('a different VIN: never saved, and the person is told', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      await care.setOdometer(hilux, 45000);
      await care.logService(
        vehicleId: hilux,
        type: ServiceType.oilAndFilter,
        date: now,
        odometerKm: 44000,
        remind: true,
      );
      connection.plugInto(VinCar(usedCarVin));
      live.tick(187654);
      await answered();

      final p = care.profileFor(hilux);
      expect(p.odometerKm, 45000);
      expect(p.source, OdometerSource.manual);
      final oil = care.remindersFor(hilux).single;
      expect(care.statusOf(oil).status, isNot(ReminderStatus.overdue));
      final check = care.carCheck!;
      expect(check.kind, CarCheckKind.otherCar);
      expect(check.vehicleId, hilux);
      expect(check.matchingVehicleId, isNull);

      // "Not now": nothing more is said or saved for this connection.
      care.dismissCarCheck();
      live.tick(187655);
      await answered();
      expect(care.carCheck, isNull);
      expect(care.profileFor(hilux).odometerKm, 45000);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect((await reread()).profileFor(hilux).odometerKm, 45000);
    });

    test('the car is another vehicle in the garage: switching to it saves '
        'the reading there', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      final corolla = await addVehicle('Corolla', vin: usedCarVin);
      expect(vehicles.active!.id, hilux);
      connection.plugInto(VinCar(usedCarVin));
      live.tick(61040);
      await answered();

      expect(care.profileFor(hilux).odometerKm, isNull);
      expect(care.carCheck?.kind, CarCheckKind.otherCar);
      expect(care.carCheck?.matchingVehicleId, corolla);

      await vehicles.setActive(corolla);
      expect(care.carCheck, isNull);
      expect(care.profileFor(corolla).odometerKm, 61040);
      expect(care.profileFor(hilux).odometerKm, isNull);
    });

    test('nothing is saved or asked while the VIN is being read', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      final car = VinCar(usedCarVin, hold: true);
      connection.plugInto(car);
      live.tick(187654);
      await answered();
      expect(care.profileFor(hilux).odometerKm, isNull);
      expect(care.carCheck, isNull);

      car.answer();
      await answered();
      expect(care.profileFor(hilux).odometerKm, isNull);
      expect(care.carCheck?.kind, CarCheckKind.otherCar);
    });

    test('a car that does not answer is judged by its odometer', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      await care.setOdometer(hilux, 45000);
      connection.plugInto(VinCar(null, fails: true));
      live.tick(45012);
      await answered();
      expect(care.profileFor(hilux).odometerKm, 45012, reason: 'believable');
      live.tick(187654);
      await answered();
      expect(care.profileFor(hilux).odometerKm, 45012);
      expect(care.carCheck?.kind, CarCheckKind.confirm);
    });

    test('the demo never has its VIN read', () async {
      await addVehicle('HiLux', vin: hiluxVin);
      final car = VinCar(hiluxVin);
      connection.set(
        ConnectionPhase.ready,
        link: SimulatedTransport(scenario: SimulationScenario.healthyDriving),
        car: car,
      );
      live.tick(48213.4);
      await answered();
      expect(car.reads, 0);
      expect(care.carCheck, isNull);
      expect(care.profileFor(vehicles.active!.id).odometerKm, isNull);
    });
  });

  group('With no VIN to go by, the reading must be a believable drive', () {
    test('a used car plugged in after this morning’s service is asked '
        'about, and your own car the next day is kept', () async {
      final cx5 = await addVehicle('CX-5');
      await care.logService(
        vehicleId: cx5,
        type: ServiceType.oilAndFilter,
        date: now,
        odometerKm: 61000,
      );
      now = now.add(const Duration(hours: 4));
      connection.set(ConnectionPhase.ready); // the used car for sale
      live.tick(187400);
      expect(care.profileFor(cx5).odometerKm, 61000);
      expect(care.profileFor(cx5).source, OdometerSource.manual);
      expect(care.carCheck?.km, 187400);
      expect(care.carCheck?.savedKm, 61000);
      care.dismissCarCheck(); // "Not this car"
      live.tick(187401);
      expect(care.carCheck, isNull, reason: 'not asked again this time');
      connection.unplug();

      now = now.add(const Duration(days: 1));
      connection.set(ConnectionPhase.ready); // your own car
      live.tick(61040);
      expect(care.profileFor(cx5).odometerKm, 61040);
      expect(care.profileFor(cx5).source, OdometerSource.readFromCar);
      expect(care.carCheck, isNull);
    });

    test('a typed-in odometer is never silently overwritten by an unknown '
        'car', () async {
      final hilux = await addVehicle('HiLux');
      await care.setOdometer(hilux, 45000);
      connection.set(ConnectionPhase.ready);
      live.tick(187654);
      expect(care.profileFor(hilux).odometerKm, 45000);
      expect(care.carCheck?.kind, CarCheckKind.confirm);
    });

    test(
      'however long ago the saved reading, a huge jump is asked about',
      () async {
        final hilux = await addVehicle('HiLux');
        connection.set(ConnectionPhase.ready);
        live.tick(48000);
        await care.confirmCar();
        connection.unplug();

        now = now.add(const Duration(days: 60));
        connection.set(ConnectionPhase.ready);
        live.tick(93000); // 45,000 km on
        expect(care.profileFor(hilux).odometerKm, 48000);
        expect(care.carCheck?.km, 93000);
        connection.unplug();

        connection.set(ConnectionPhase.ready);
        live.tick(56000); // 8,000 km on: a lot of driving, but believable
        expect(care.profileFor(hilux).odometerKm, 56000);
        expect(care.carCheck, isNull);
      },
    );

    test('a reading taken from another car before can be corrected by your '
        'own car', () async {
      // Saved by an earlier version from a used car that was plugged in.
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(187654);
      await care.confirmCar();
      expect(care.profileFor(hilux).odometerKm, 187654);
      connection.unplug();

      now = now.add(const Duration(days: 1));
      connection.set(ConnectionPhase.ready);
      live.tick(45010);
      // Lower than a car reading: maybe this is the other car. Asked.
      expect(care.profileFor(hilux).odometerKm, 187654);
      expect(care.carCheck?.km, 45010);
      expect(care.carCheck?.savedKm, 187654);
      await care.confirmCar();
      expect(care.profileFor(hilux).odometerKm, 45010);
      // Confirmed for this connection: later readings follow.
      live.tick(45011.5);
      expect(care.profileFor(hilux).odometerKm, 45011.5);
    });

    test('a VIN match corrects a reading taken from another car', () async {
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(187654);
      await care.confirmCar();
      connection.unplug();
      await vehicles.update(vehicles.byId(hilux)!.copyWith(vin: hiluxVin));

      connection.plugInto(VinCar(hiluxVin));
      live.tick(45010);
      await answered();
      expect(care.profileFor(hilux).odometerKm, 45010);
      expect(care.carCheck, isNull);
    });

    test(
      'a lower reading than one you typed in leaves yours, unasked',
      () async {
        final hilux = await addVehicle('HiLux');
        await care.setOdometer(hilux, 60000);
        connection.set(ConnectionPhase.ready);
        live.tick(48213.4);
        expect(care.profileFor(hilux).odometerKm, 60000);
        expect(care.carCheck, isNull);
      },
    );

    test('"Not this car" lasts until the scanner is unplugged', () async {
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      care.dismissCarCheck();
      live.tick(48214);
      expect(care.carCheck, isNull);
      expect(care.profileFor(hilux).odometerKm, isNull);

      connection.unplug();
      connection.set(ConnectionPhase.ready);
      live.tick(48214);
      expect(care.carCheck?.km, 48214, reason: 'a new connection asks again');
    });

    test(
      'a reading of 0 km is no odometer: nothing is asked or saved',
      () async {
        final hilux = await addVehicle('HiLux');
        connection.set(ConnectionPhase.ready);
        live.tick(48213.4);
        await care.confirmCar();
        live.tick(0);
        expect(care.carCheck, isNull);
        expect(care.profileFor(hilux).odometerKm, 48213.4);
      },
    );

    test('the question goes when the scanner is unplugged', () async {
      await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      expect(care.carCheck, isNotNull);
      var notified = 0;
      care.addListener(() => notified++);
      connection.unplug();
      expect(care.carCheck, isNull);
      expect(notified, 1);
    });

    test('typing the odometer in answers the question', () async {
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      expect(care.carCheck, isNotNull);
      await care.setOdometer(hilux, 48213);
      expect(care.carCheck, isNull);
      expect(care.profileFor(hilux).odometerKm, 48213.4, reason: 'believable');
    });

    test('confirming saves straight away; a failed save says so and keeps '
        'the question', () async {
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      store.failWrites = true;
      await expectLater(care.confirmCar(), throwsStateError);
      expect(care.profileFor(hilux).odometerKm, isNull);
      expect(care.carCheck?.km, 48213.4);

      store.failWrites = false;
      await care.confirmCar();
      expect(store.careWrites, 1);
      expect((await reread()).profileFor(hilux).odometerKm, 48213.4);
    });
  });

  group('A scanner moved to another car mid-connection', () {
    test('forgets that the last car was this vehicle', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      final car = VinCar(hiluxVin);
      connection.plugInto(car);
      live.tick(48213.4);
      await answered();
      expect(care.profileFor(hilux).odometerKm, 48213.4);

      // An adapter with its own power, moved into a used car: the link
      // stays up, so what was learnt about the last car must not carry over.
      now = now.add(const Duration(minutes: 10));
      car.vin = usedCarVin;
      live.tick(187654);
      expect(care.profileFor(hilux).odometerKm, 48213.4);
      await answered();
      expect(car.reads, 2, reason: 'the VIN is asked again');
      expect(care.profileFor(hilux).odometerKm, 48213.4);
      expect(care.carCheck?.kind, CarCheckKind.otherCar);
    });

    test('without a VIN, a confirmed car is asked about again', () async {
      final hilux = await addVehicle('HiLux');
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      await care.confirmCar();
      now = now.add(const Duration(minutes: 10));
      live.tick(187654);
      expect(care.profileFor(hilux).odometerKm, 48213.4);
      expect(care.carCheck?.km, 187654);
      expect(care.carMatchFor(hilux), CarMatch.unknown);
    });
  });

  group('What is known about the car, for anything else kept with a '
      'vehicle (a battery test)', () {
    test('its VIN decides, once it has been read', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      final corolla = await addVehicle('Corolla', vin: usedCarVin);
      final car = VinCar(hiluxVin, hold: true);
      connection.plugInto(car);
      expect(care.carMatchFor(hilux), CarMatch.unknown, reason: 'reading');

      car.answer();
      await answered();
      expect(care.carMatchFor(hilux), CarMatch.same);
      expect(care.carMatchFor(corolla), CarMatch.different);

      connection.unplug();
      expect(care.carMatchFor(hilux), CarMatch.unknown);
    });

    test('with no VIN, what the person says decides, until the scanner is '
        'unplugged', () async {
      final hilux = await addVehicle('HiLux');
      await care.setOdometer(hilux, 48000);
      connection.set(ConnectionPhase.ready);
      live.tick(48213.4);
      // Taken as a believable drive on, but that is not proof of the car.
      expect(care.profileFor(hilux).odometerKm, 48213.4);
      expect(care.carMatchFor(hilux), CarMatch.unknown);

      now = now.add(const Duration(minutes: 1));
      live.tick(187654); // the scanner moved to another car
      care.dismissCarCheck(); // "Not this car"
      expect(care.carMatchFor(hilux), CarMatch.different);

      connection.unplug();
      connection.set(ConnectionPhase.ready);
      live.tick(48214);
      expect(care.carMatchFor(hilux), CarMatch.unknown);
      live.tick(187654);
      await care.confirmCar();
      expect(care.carMatchFor(hilux), CarMatch.same);
    });

    test('the demo is never taken for a garage vehicle', () async {
      final hilux = await addVehicle('HiLux', vin: hiluxVin);
      connection.set(
        ConnectionPhase.ready,
        link: SimulatedTransport(scenario: SimulationScenario.healthyDriving),
        car: VinCar(hiluxVin),
      );
      live.tick(48213.4);
      await answered();
      expect(care.carMatchFor(hilux), CarMatch.unknown);
      expect(care.carMatchFor('not-in-the-garage'), CarMatch.unknown);
    });
  });
}
