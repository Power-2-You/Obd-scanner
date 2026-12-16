import 'dart:async';

import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

import '../obd/test_support.dart';

/// A connection whose state the test sets directly. [link] is a real
/// (Bluetooth) scanner unless the test passes a simulated one.
class TestConnection extends ConnectionController {
  TestConnection()
    : super(
        gateway: NullGateway(),
        settings: SettingsRepository(MemoryDocumentStore()),
        log: DiagnosticLog(),
        telemetry: Telemetry(log: DiagnosticLog()),
      );

  void set(ConnectionPhase p, {ObdTransport? link, Elm327Session? car}) {
    phase = p;
    transport = link ?? (p == ConnectionPhase.idle ? null : ScriptedElm({}));
    session = car;
    notifyListeners();
  }

  /// A real scanner in a car whose VIN reads as [vin].
  void plugInto(VinCar vin) => set(ConnectionPhase.ready, car: vin);

  void unplug() => set(ConnectionPhase.idle);
}

/// Live data whose odometer the test sets; [tick] is one polling cycle.
class TestLive extends LiveDataController {
  TestLive(ConnectionController c)
    : super(
        connection: c,
        settings: SettingsRepository(MemoryDocumentStore()),
        log: DiagnosticLog(),
      );

  double? odometer;

  @override
  double? freshValueByKey(String key) =>
      key == VehicleCareRepository.odometerKey ? odometer : null;

  void tick([double? km]) {
    if (km != null) odometer = km;
    notifyListeners();
  }
}

/// A session whose car answers the VIN request with [vin] (null: the car
/// does not report one). With [hold], the answer waits until [answer].
class VinCar extends Elm327Session {
  VinCar(this.vin, {bool hold = false, this.fails = false, this.error})
    : _held = hold ? Completer<void>() : null,
      super(
        channel: ElmChannel(transport: ScriptedElm({}), log: DiagnosticLog()),
        log: DiagnosticLog(),
      );

  /// What the car plugged in answers; change it to move the scanner to
  /// another car without unplugging it.
  String? vin;
  final bool fails;

  /// What the read throws instead of answering, if anything.
  final Object? error;
  final Completer<void>? _held;
  int reads = 0;

  void answer() => _held?.complete();

  @override
  Future<String?> readVin() async {
    reads++;
    await _held?.future;
    final e = error;
    if (e != null) throw e;
    if (fails) throw StateError('no answer');
    return vin;
  }
}

/// Counts what is written under the care key; with [failWrites] every
/// write fails, as on a full disk.
class CareCountingStore extends MemoryDocumentStore {
  int careWrites = 0;
  bool failWrites = false;

  @override
  Future<void> write(String key, Object json) {
    if (failWrites) throw StateError('disk full');
    if (key == VehicleCareRepository.storageKey) careWrites++;
    return super.write(key, json);
  }
}

/// A phone store whose files can be made unreadable, or unwritable, one key
/// at a time.
class TroubledStore extends MemoryDocumentStore {
  final Map<String, Object> readErrors = {};
  final Map<String, Object> writeErrors = {};
  final List<String> writes = [];

  @override
  Future<Object?> read(String key) async {
    final e = readErrors[key];
    if (e != null) throw e;
    return super.read(key);
  }

  @override
  Future<void> write(String key, Object json) async {
    final e = writeErrors[key];
    if (e != null) throw e;
    writes.add(key);
    return super.write(key, json);
  }

  /// A copy of [keys] from [from], so a seeded phone can be made troubled.
  static Future<TroubledStore> copy(
    DocumentStore from,
    Iterable<String> keys,
  ) async {
    final to = TroubledStore();
    for (final k in keys) {
      final v = await from.read(k);
      if (v != null) await to.write(k, v);
    }
    to.writes.clear();
    return to;
  }
}
