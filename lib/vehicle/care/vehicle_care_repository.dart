import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exception.dart';
import '../../device/connection_controller.dart';
import '../../obd/elm327_session.dart';
import '../../obd/live_data_controller.dart';
import '../../storage/document_store.dart';
import '../../storage/serial_queue.dart';
import '../vehicle.dart';
import '../vehicle_repository.dart';
import 'car_check.dart';
import 'care_models.dart';
import 'reminder_status.dart';

export '../vehicle_repository.dart' show LoadProblem;
export 'car_check.dart';
export 'care_models.dart';
export 'reminder_status.dart';

/// Service history, reminders and care details (odometer, tyre pressures)
/// for the vehicles in the garage. Kept only on this phone: none of it is
/// backed up or sent anywhere, and [removeVehicle] / [clearAll] delete it.
class VehicleCareRepository extends ChangeNotifier {
  VehicleCareRepository(
    this.store, {
    DateTime Function()? clock,
    this.odometerSaveDelay = const Duration(seconds: 20),
  }) : _clock = clock ?? DateTime.now;

  final DocumentStore store;

  /// An odometer read from the car is saved at most this often while it
  /// keeps changing (and straight away when the scanner disconnects).
  final Duration odometerSaveDelay;
  final DateTime Function() _clock;

  static const storageKey = 'vehicle_care';
  static const _quarantineKey = 'vehicle_care_quarantine';

  /// Version of the on-disk layout.
  static const schemaVersion = 1;

  /// Live-data key of the car's odometer (PID A6).
  static const odometerKey = 'odometer';

  /// When it is not known that the car plugged in is the vehicle in use, its
  /// odometer is saved only if it has moved on from the saved reading by at
  /// most this much per day since that reading…
  static const double maxCarKmPerDay = 1500;

  /// …counting at most this many days: however old the saved reading, a
  /// bigger jump is asked about rather than saved.
  static const double maxPlausibleDays = 7;

  /// Within one connection a reading may move by this much plus a drive at
  /// [_maxSpeedKmh] since the last one. More, and the scanner is in a
  /// different car (an adapter with its own power, moved across).
  static const double _sessionSlackKm = 5;
  static const double _maxSpeedKmh = 250;

  /// A reading this little below the saved one is the same reading, rounded.
  static const double _sameReadingKm = 1;
  static const _uuid = Uuid();

  /// In the order they were added; [recordsFor] sorts them.
  final List<ServiceRecord> _records = [];
  final List<Reminder> _reminders = [];
  final Map<String, VehicleCareProfile> _profiles = {};

  /// Vehicles whose "Set up service reminders" prompt was put away.
  final Set<String> _promptDismissed = {};
  final SerialQueue _queue = SerialQueue();

  bool loaded = false;

  /// Why the saved service history could not be used as it was; null when
  /// it loaded as saved (or nothing was saved yet).
  LoadProblem? loadProblem;

  /// Saved items that could not be read on the last load. They are kept in
  /// a separate file for support instead of being dropped.
  int quarantinedCount = 0;
  bool _noticeDismissed = false;

  Timer? _odometerTimer;
  bool _odometerDirty = false;
  VoidCallback? _unbind;
  bool _disposed = false;

  /// The repository's clock, so screens measure "due in 3 days" from the
  /// same day the statuses were worked out on.
  DateTime get now => _clock();

  // ------------------------------------------------------------------ load

  Future<void> load() async {
    try {
      await _absorb(await store.read(storageKey));
    } on StorageException {
      // The store could not read the file and has set it aside.
      _clearMemory();
      loadProblem = LoadProblem.reset;
    } catch (_) {
      // Left as it is; [_ensureWritable] tries again before anything is
      // saved, so an intact log is never replaced by an empty one.
      _clearMemory();
      loadProblem = LoadProblem.unreadable;
    }
    loaded = true;
    _notify();
  }

  /// Whether the garage should say, once, that some of the service history
  /// could not be read (see [loadProblem] and [quarantinedCount]).
  bool get hasLoadNotice =>
      !_noticeDismissed && (loadProblem != null || quarantinedCount > 0);

  /// The person has seen [hasLoadNotice]'s message.
  void dismissLoadNotice() {
    if (_noticeDismissed) return;
    _noticeDismissed = true;
    _notify();
  }

  /// Tries again to open a service log that could not be opened at load.
  /// True when it could.
  Future<bool> retryLoad() => _queue.run(() async {
    try {
      if (await _ensureWritable()) {
        _notify();
        _reconsider();
      }
      return true;
    } on StorageException {
      return false;
    }
  });

  void _clearMemory() {
    _records.clear();
    _reminders.clear();
    _profiles.clear();
    _promptDismissed.clear();
    quarantinedCount = 0;
  }

  /// Takes [j] (what is saved) into memory. Items that cannot be read are
  /// set aside, once.
  Future<void> _absorb(Object? j) async {
    loadProblem = null;
    if (j == null) {
      _clearMemory();
      return;
    }
    if (j is! Map) {
      // Saved, but not a service log: kept for support, and the log starts
      // again.
      _clearMemory();
      loadProblem = LoadProblem.reset;
      await _quarantine([j]);
      return;
    }
    final bad = <Object?>[];
    // One unreadable item must not cost the user the others.
    List<T> parse<T>(Object? raw, T Function(Map<String, dynamic>) read) {
      final out = <T>[];
      if (raw is! List) return out;
      for (final item in raw) {
        try {
          if (item is! Map) throw const FormatException('not an object');
          out.add(read(Map<String, dynamic>.from(item)));
        } catch (_) {
          bad.add(item);
        }
      }
      return out;
    }

    final records = parse(j['records'], ServiceRecord.fromJson);
    final reminders = parse(j['reminders'], Reminder.fromJson);
    final profiles = parse(j['profiles'], VehicleCareProfile.fromJson);
    final dismissed = j['dismissedPrompts'];
    _records
      ..clear()
      ..addAll(records);
    _reminders
      ..clear()
      ..addAll(reminders);
    _profiles
      ..clear()
      ..addEntries(profiles.map((p) => MapEntry(p.vehicleId, p)));
    _promptDismissed
      ..clear()
      ..addAll([
        if (dismissed is List)
          for (final id in dismissed)
            if (id is String) id,
      ]);
    quarantinedCount = bad.length;
    // Saved again without them, so they are set aside only once.
    if (bad.isNotEmpty && await _quarantine(bad)) {
      try {
        await store.write(storageKey, _toJson());
      } catch (_) {}
    }
  }

  /// Keeps [bad] in the quarantine file. False when that could not be saved.
  Future<bool> _quarantine(List<Object?> bad) async {
    try {
      final existing = await store.read(_quarantineKey);
      await store.write(_quarantineKey, [
        if (existing is List) ...existing,
        for (final b in bad)
          {'at': DateTime.now().toIso8601String(), 'item': b},
      ]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Before anything is saved: a log that could not be opened at load is
  /// read again first. True when that changed what is in memory. Throws
  /// [StorageException] while it still cannot be read.
  Future<bool> _ensureWritable() async {
    if (loadProblem != LoadProblem.unreadable) return false;
    final Object? j;
    try {
      j = await store.read(storageKey);
    } on StorageException {
      // Now found unreadable and set aside by the store: start again.
      _clearMemory();
      loadProblem = LoadProblem.reset;
      return true;
    } catch (e) {
      throw StorageException(
        'Your service history couldn’t be opened, so nothing was changed.',
        detail: '$e',
      );
    }
    await _absorb(j);
    return true;
  }

  // --------------------------------------------------------------- reading

  /// Services logged for every vehicle on this phone.
  int get recordCount => _records.length;

  /// Newest first; services logged on the same day, most recently logged
  /// first.
  List<ServiceRecord> recordsFor(String vehicleId) {
    final indexed = [
      for (final (i, r) in _records.indexed)
        if (r.vehicleId == vehicleId) (i, r),
    ];
    indexed.sort((a, b) {
      final byDate = b.$2.date.compareTo(a.$2.date);
      return byDate != 0 ? byDate : b.$1.compareTo(a.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  /// In [ServiceType] order ("other" ones by name).
  List<Reminder> remindersFor(String vehicleId) =>
      [
        for (final r in _reminders)
          if (r.vehicleId == vehicleId) r,
      ]..sort((a, b) {
        final byType = a.type.index.compareTo(b.type.index);
        return byType != 0
            ? byType
            : a.displayTitle.toLowerCase().compareTo(
                b.displayTitle.toLowerCase(),
              );
      });

  bool hasReminders(String vehicleId) =>
      _reminders.any((r) => r.vehicleId == vehicleId);

  /// The vehicle's odometer and tyre placard; empty when nothing is saved.
  VehicleCareProfile profileFor(String vehicleId) =>
      _profiles[vehicleId] ?? VehicleCareProfile(vehicleId: vehicleId);

  ServiceRecord? recordById(String id) {
    for (final r in _records) {
      if (r.id == id) return r;
    }
    return null;
  }

  Reminder? reminderById(String id) {
    for (final r in _reminders) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// The latest logged service that [reminder] is for.
  ServiceRecord? lastServiceFor(Reminder reminder) => _latestWhere(
    reminder.vehicleId,
    (r) => reminder.matches(r.type, r.title),
  );

  /// The latest logged service of [type].
  ServiceRecord? lastRecordOf(String vehicleId, ServiceType type) =>
      _latestWhere(vehicleId, (r) => r.type == type);

  /// Sum of the costs that were logged; null when none were.
  double? totalCost(String vehicleId) {
    double? sum;
    for (final r in _records) {
      if (r.vehicleId == vehicleId && r.cost != null) {
        sum = (sum ?? 0) + r.cost!;
      }
    }
    return sum;
  }

  /// [reminder] measured against today and its vehicle's odometer.
  ReminderDue statusOf(Reminder reminder) {
    final p = profileFor(reminder.vehicleId);
    return ReminderDue.evaluate(
      reminder,
      now: _clock(),
      odometerKm: p.odometerKm,
      odometerAt: p.odometerAt,
    );
  }

  /// The vehicle's switched-on reminders, most pressing first (see
  /// [ReminderDue.urgency]).
  List<ReminderDue> upNext(String vehicleId, {int? limit}) {
    final list = [
      for (final r in remindersFor(vehicleId))
        if (r.enabled) statusOf(r),
    ]..sort(ReminderDue.compareUrgency);
    return limit == null || list.length <= limit
        ? list
        : list.sublist(0, limit);
  }

  bool isSetupPromptDismissed(String vehicleId) =>
      _promptDismissed.contains(vehicleId);

  /// Everything kept, readable, for "Export my data".
  Map<String, Object?> exportJson() => _toJson();

  // ------------------------------------------------------- service history

  /// Saves a service. If it is the latest of its kind, the matching reminder
  /// is rescheduled from it (last done, next due by date and odometer); with
  /// [remind] and no matching reminder, one is created from the type's
  /// typical interval. A higher odometer than the one saved becomes the
  /// vehicle's odometer.
  Future<ServiceRecord> logService({
    required String vehicleId,
    required ServiceType type,
    required DateTime date,
    double? odometerKm,
    double? cost,
    String? workshop,
    String? notes,
    String? title,
    bool remind = false,
  }) async {
    final record = ServiceRecord(
      id: _uuid.v4(),
      vehicleId: vehicleId,
      type: type,
      date: CareDates.dateOnly(date),
      odometerKm: odometerKm,
      cost: cost,
      workshop: _clean(workshop),
      notes: _clean(notes),
      title: type == ServiceType.other ? _clean(title) : null,
    );
    await _commit(() {
      _records.add(record);
      _absorbOdometer(record);
      final existing = _reminderFor(record);
      if (existing != null) {
        _reschedule(existing, record);
      } else if (remind && type.hasTypicalInterval) {
        _reminders.add(
          _scheduleFrom(
            Reminder(
              id: _uuid.v4(),
              vehicleId: vehicleId,
              type: type,
              repeatMonths: type.typicalMonths,
              repeatKm: type.typicalKm,
            ),
            record,
          ),
        );
      }
      return true;
    });
    return record;
  }

  /// Saves changes to a logged service. When it is still the latest of its
  /// kind, its reminder follows the corrected date and odometer.
  Future<void> updateRecord(ServiceRecord record) => _commit(() {
    final i = _records.indexWhere((r) => r.id == record.id);
    if (i < 0) return false;
    final fixed = ServiceRecord(
      id: record.id,
      vehicleId: record.vehicleId,
      type: record.type,
      date: CareDates.dateOnly(record.date),
      odometerKm: record.odometerKm,
      cost: record.cost,
      workshop: _clean(record.workshop),
      notes: _clean(record.notes),
      title: record.type == ServiceType.other ? _clean(record.title) : null,
    );
    _records[i] = fixed;
    _absorbOdometer(fixed);
    final reminder = _reminderFor(fixed);
    if (reminder != null) _reschedule(reminder, fixed);
    return true;
  });

  /// Deletes a logged service. Reminders stay as they are.
  Future<void> deleteRecord(String id) => _commit(() {
    final before = _records.length;
    _records.removeWhere((r) => r.id == id);
    return _records.length != before;
  });

  // ------------------------------------------------------------- reminders

  /// Adds a reminder. Without a due date or odometer it is scheduled from
  /// the last time that service was logged, if it was.
  Future<Reminder> addReminder({
    required String vehicleId,
    required ServiceType type,
    DateTime? dueDate,
    double? dueOdometerKm,
    int? repeatMonths,
    int? repeatKm,
    String? title,
    bool enabled = true,
  }) async {
    final draft = Reminder(
      id: _uuid.v4(),
      vehicleId: vehicleId,
      type: type,
      dueDate: dueDate == null ? null : CareDates.dateOnly(dueDate),
      dueOdometerKm: dueOdometerKm,
      repeatMonths: repeatMonths,
      repeatKm: repeatKm,
      enabled: enabled,
      title: type == ServiceType.other ? _clean(title) : null,
    );
    late Reminder added;
    await _commit(() {
      added = _withHistory(draft);
      _reminders.add(added);
      return true;
    });
    return added;
  }

  /// Adds reminders for [types] with their typical intervals, each scheduled
  /// from its last logged service when there is one. Types that already
  /// have a reminder, and "other", are skipped.
  Future<List<Reminder>> addTypicalReminders(
    String vehicleId,
    Iterable<ServiceType> types,
  ) async {
    final added = <Reminder>[];
    await _commit(() {
      // Worked out here, against what is saved, not before.
      final have = {
        for (final r in _reminders)
          if (r.vehicleId == vehicleId) r.type,
      };
      for (final t in types.toSet()) {
        if (t == ServiceType.other || have.contains(t)) continue;
        final r = _withHistory(
          Reminder(
            id: _uuid.v4(),
            vehicleId: vehicleId,
            type: t,
            repeatMonths: t.typicalMonths,
            repeatKm: t.typicalKm,
          ),
        );
        _reminders.add(r);
        added.add(r);
      }
      return added.isNotEmpty;
    });
    return added;
  }

  Future<void> updateReminder(Reminder reminder) => _commit(() {
    final i = _reminders.indexWhere((r) => r.id == reminder.id);
    if (i < 0) return false;
    _reminders[i] = reminder;
    return true;
  });

  Future<void> setReminderEnabled(String id, bool enabled) => _commit(() {
    final i = _reminders.indexWhere((r) => r.id == id);
    if (i < 0 || _reminders[i].enabled == enabled) return false;
    _reminders[i] = _reminders[i].copyWith(enabled: enabled);
    return true;
  });

  Future<void> deleteReminder(String id) => _commit(() {
    final before = _reminders.length;
    _reminders.removeWhere((r) => r.id == id);
    return _reminders.length != before;
  });

  /// Puts away the dashboard's "Set up service reminders" prompt for
  /// [vehicleId].
  Future<void> dismissSetupPrompt(String vehicleId) =>
      _commit(() => _promptDismissed.add(vehicleId));

  // --------------------------------------------------------------- profile

  /// The odometer as the person typed it. Lower than before is allowed:
  /// this is how a wrong reading is corrected.
  Future<void> setOdometer(String vehicleId, double km) => _commit(() {
    _profiles[vehicleId] = profileFor(vehicleId).copyWith(
      odometerKm: km,
      odometerAt: _clock(),
      source: OdometerSource.manual,
    );
    return true;
  });

  /// Recommended cold pressures from the door-jamb placard, in psi. Null
  /// clears one.
  Future<void> setTyrePressures(
    String vehicleId, {
    double? frontPsi,
    double? rearPsi,
  }) => _commit(() {
    _profiles[vehicleId] = profileFor(vehicleId).copyWith(
      tyreFrontPsi: frontPsi,
      tyreRearPsi: rearPsi,
      clearTyreFront: frontPsi == null,
      clearTyreRear: rearPsi == null,
    );
    return true;
  });

  // ---------------------------------------------------------- the scanner

  VehicleRepository? _garage;
  ConnectionController? _connection;

  /// The car on the current real connection; null when there is none.
  _CarSession? _car;
  CarCheck? _check;
  _CarSession? _checkSession;

  /// The open question about the car plugged in, if there is one: whether
  /// it is the vehicle in use. Gone when the scanner disconnects.
  CarCheck? get carCheck => _check;

  /// Whether the car plugged into a real scanner right now is [vehicleId],
  /// by the same check the odometer goes through: its VIN, or what the
  /// person answered for this connection. A believable odometer alone is
  /// not enough, so it stays [CarMatch.unknown] – as it does with the demo
  /// or no scanner connected. For anything else measured on the car that is
  /// kept with a vehicle, such as a battery test.
  CarMatch carMatchFor(String vehicleId) {
    final c = _connection;
    final car = _car;
    final garage = _garage;
    if (c == null || !c.isReady || c.isSimulated) return CarMatch.unknown;
    final v = garage?.byId(vehicleId);
    if (car == null || garage == null || v == null) return CarMatch.unknown;
    return switch (_identify(car, v, garage)) {
      _Identity.same => CarMatch.same,
      _Identity.different => CarMatch.different,
      _Identity.checking || _Identity.unknown => CarMatch.unknown,
    };
  }

  /// Keeps the active vehicle's odometer current from a real (never a
  /// simulated) scanner, once the car plugged in is known to be that
  /// vehicle: its VIN matches the saved one, the person said so, or – with
  /// no VIN to go by – the reading is a believable drive on from the saved
  /// one. Anything else is asked about ([carCheck]) and never saved by
  /// itself. A reading only raises a typed-in odometer, and saves are
  /// spread out while it changes.
  ///
  /// Also removes what is still kept for vehicles that were removed from
  /// [vehicles] but whose records could not be deleted then.
  void bindScanner({
    required LiveDataController live,
    required ConnectionController connection,
    required VehicleRepository vehicles,
  }) {
    _unbind?.call();
    _garage = vehicles;
    _connection = connection;
    void onLive() {
      // Demo data never becomes part of a real car's record.
      if (!_syncCar()) return;
      final km = live.freshValueByKey(odometerKey);
      if (km != null) _onCarReading(km);
    }

    void onConnection() {
      _syncCar();
      if (!connection.isReady) _saveOdometerNow();
    }

    void onGarage() {
      if (_syncCar()) _reconsider();
    }

    live.addListener(onLive);
    connection.addListener(onConnection);
    vehicles.addListener(onGarage);
    _unbind = () {
      live.removeListener(onLive);
      connection.removeListener(onConnection);
      vehicles.removeListener(onGarage);
      _garage = null;
      _connection = null;
      _car = null;
      _check = null;
      _checkSession = null;
    };
    _syncCar();
    _pruneOrphans(vehicles);
  }

  /// The person says the car plugged in is [CarCheck.vehicleId]: the
  /// reading is saved now, and the car's later readings follow until the
  /// scanner is disconnected. Throws when it cannot be saved.
  Future<void> confirmCar() async {
    final check = _check;
    final session = _checkSession;
    if (check == null || check.kind != CarCheckKind.confirm) return;
    await _commit(() {
      _profiles[check.vehicleId] = profileFor(check.vehicleId).copyWith(
        odometerKm: check.km,
        odometerAt: check.at,
        source: OdometerSource.readFromCar,
      );
      return true;
    });
    if (session != null && identical(_car, session)) {
      session.answers[check.vehicleId] = true;
    }
    if (identical(_check, check)) _setCheck(null, null);
    _reconsider();
  }

  /// The person says the car plugged in is not [CarCheck.vehicleId], or
  /// puts the question away: nothing more is asked or saved for that
  /// vehicle until the scanner is disconnected.
  void dismissCarCheck() {
    final check = _check;
    if (check == null) return;
    final session = _checkSession;
    if (session != null && identical(_car, session)) {
      session.answers[check.vehicleId] = false;
    }
    _setCheck(null, null);
  }

  /// Follows the connection: a new real connection is a new car to check.
  /// True while a real car is connected.
  bool _syncCar() {
    final c = _connection;
    if (c == null || !c.isReady || c.isSimulated) {
      if (_car != null || _check != null) {
        _car = null;
        _setCheck(null, null);
      }
      return false;
    }
    final link = c.session ?? c.transport;
    if (_car == null || !identical(_car!.link, link)) {
      _car = _CarSession(link);
      _setCheck(null, null);
    }
    _readVinIfUseful();
    return true;
  }

  void _onCarReading(double km) {
    // Not an odometer reading (some cars answer 0): nothing to go on.
    if (!km.isFinite || km <= 0 || km > CareRules.maxOdometerKm) return;
    final car = _car!;
    final now = _clock();
    final last = car.km;
    final lastAt = car.kmAt;
    if (last != null && lastAt != null) {
      final hours = math.max(0, now.difference(lastAt).inSeconds) / 3600;
      if ((km - last).abs() > _sessionSlackKm + hours * _maxSpeedKmh) {
        // The scanner is in a different car now: what was settled about the
        // last one does not hold for this one.
        car.forgetIdentity();
        _setCheck(null, null);
        _readVinIfUseful();
      }
    }
    car
      ..km = km
      ..kmAt = now;
    _reconsider();
  }

  /// Reads the car's VIN once per car, when a garage vehicle has one to
  /// compare it with. The VIN stays in memory for that and is never saved
  /// or logged.
  void _readVinIfUseful() {
    final car = _car;
    final garage = _garage;
    if (car == null || garage == null) return;
    if (car.vinState != _VinState.notRead) return;
    if (!garage.vehicles.any((v) => _vinOf(v) != null)) return;
    final session = _connection?.session;
    if (session == null) {
      car.vinState = _VinState.read; // cannot ask: judged by the odometer
      return;
    }
    car.vinState = _VinState.reading;
    unawaited(_readVin(car, session, car.generation));
  }

  Future<void> _readVin(
    _CarSession car,
    Elm327Session session,
    int generation,
  ) async {
    String? vin;
    try {
      vin = await session.readVin();
    } catch (_) {
      // No answer: the car is judged by its odometer instead.
    }
    if (_disposed || !identical(_car, car) || car.generation != generation) {
      return;
    }
    car
      ..vin = vin?.toUpperCase()
      ..vinState = _VinState.read;
    _reconsider();
  }

  /// Works out what the latest reading means for the vehicle in use: saved,
  /// asked about, or neither.
  void _reconsider() {
    final car = _car;
    final garage = _garage;
    if (car == null || garage == null) return;
    if (!loaded || loadProblem == LoadProblem.unreadable) return;
    final v = garage.active;
    if (v == null) {
      _setCheck(null, null);
      return;
    }
    final km = car.km;
    switch (_identify(car, v, garage)) {
      case _Identity.checking:
        _setCheck(null, null);
      case _Identity.different:
        _setCheck(
          car.answers[v.id] == false
              ? null
              : CarCheck.otherCar(
                  vehicleId: v.id,
                  at: _clock(),
                  matchingVehicleId: _vehicleWithVin(
                    garage,
                    car.vin,
                    except: v.id,
                  )?.id,
                ),
          car,
        );
      case _Identity.same:
        _setCheck(null, null);
        if (km != null) _takeCarOdometer(v.id, km, confirmed: true);
      case _Identity.unknown:
        if (km == null) {
          _setCheck(null, null);
          return;
        }
        switch (_judge(v.id, km)) {
          case _Verdict.take:
            _setCheck(null, null);
            _takeCarOdometer(v.id, km);
          case _Verdict.ask:
            _setCheck(
              CarCheck.confirm(
                vehicleId: v.id,
                km: km,
                at: car.kmAt ?? _clock(),
                savedKm: profileFor(v.id).odometerKm,
              ),
              car,
            );
          case _Verdict.ignore:
            _setCheck(null, null);
        }
    }
  }

  _Identity _identify(_CarSession car, Vehicle v, VehicleRepository garage) {
    final answer = car.answers[v.id];
    if (answer != null) return answer ? _Identity.same : _Identity.different;
    switch (car.vinState) {
      case _VinState.reading:
        return _Identity.checking;
      case _VinState.notRead:
        return _Identity.unknown; // no VIN in the garage to compare with
      case _VinState.read:
        break;
    }
    final carVin = car.vin;
    if (carVin == null) return _Identity.unknown;
    final own = _vinOf(v);
    if (own != null) {
      return own == carVin ? _Identity.same : _Identity.different;
    }
    // This vehicle has no VIN saved, but another one is this car.
    return _vehicleWithVin(garage, carVin, except: v.id) == null
        ? _Identity.unknown
        : _Identity.different;
  }

  /// With no VIN to go by: is [km] a believable drive on from what is saved
  /// for [vehicleId]?
  _Verdict _judge(String vehicleId, double km) {
    final p = profileFor(vehicleId);
    final stored = p.odometerKm;
    final at = p.odometerAt;
    if (stored == null || at == null) return _Verdict.ask;
    if (km > stored) {
      final days = (_clock().difference(at).inMinutes / 1440).clamp(
        1.0,
        maxPlausibleDays,
      );
      return km - stored <= days * maxCarKmPerDay
          ? _Verdict.take
          : _Verdict.ask;
    }
    // Lower than a reading that came from a car – maybe another car: ask.
    // Lower than one typed in: the person's figure stays.
    if (km < stored - _sameReadingKm &&
        p.source == OdometerSource.readFromCar) {
      return _Verdict.ask;
    }
    return _Verdict.ignore;
  }

  void _setCheck(CarCheck? next, _CarSession? session) {
    final changed = next == null ? _check != null : !next.asks(_check);
    _check = next;
    _checkSession = next == null ? null : session;
    if (changed) _notify();
  }

  static String? _vinOf(Vehicle v) {
    final s = v.vin?.trim().toUpperCase() ?? '';
    return s.isEmpty ? null : s;
  }

  static Vehicle? _vehicleWithVin(
    VehicleRepository garage,
    String? vin, {
    required String except,
  }) {
    if (vin == null) return null;
    for (final v in garage.vehicles) {
      if (v.id != except && _vinOf(v) == vin) return v;
    }
    return null;
  }

  /// Saves [km] as [vehicleId]'s odometer when it is higher than the saved
  /// one; a car [confirmed] as the vehicle also corrects a reading that came
  /// from a car downwards.
  void _takeCarOdometer(String vehicleId, double km, {bool confirmed = false}) {
    if (!loaded || loadProblem == LoadProblem.unreadable) return;
    if (!km.isFinite || km <= 0 || km > CareRules.maxOdometerKm) return;
    final p = profileFor(vehicleId);
    final stored = p.odometerKm;
    if (stored != null && km <= stored) {
      final corrects =
          confirmed &&
          p.source == OdometerSource.readFromCar &&
          km < stored - _sameReadingKm;
      if (!corrects) return;
    }
    _profiles[vehicleId] = p.copyWith(
      odometerKm: km,
      odometerAt: _clock(),
      source: OdometerSource.readFromCar,
    );
    _odometerDirty = true;
    _odometerTimer ??= Timer(odometerSaveDelay, _saveOdometerNow);
    // Screens show whole kilometres; tenths need no rebuild.
    if (stored == null ||
        stored.floor() != km.floor() ||
        p.source != OdometerSource.readFromCar) {
      _notify();
    }
  }

  void _saveOdometerNow() {
    _odometerTimer?.cancel();
    _odometerTimer = null;
    if (!_odometerDirty) return;
    _queue
        .run(() async {
          if (!_odometerDirty) return;
          await _ensureWritable();
          if (_odometerDirty) await _persist();
        })
        .catchError((Object e) {
          // Kept in memory and saved with the next change.
          debugPrint('Odometer not saved: $e');
        });
  }

  // ----------------------------------------------------------- removing

  /// Removes everything kept for [vehicleId] (the vehicle was deleted),
  /// including set-aside items that name it.
  Future<void> removeVehicle(String vehicleId) => removeVehicles({vehicleId});

  /// Removes everything kept for [vehicleIds] (vehicles that were deleted),
  /// including set-aside items that name one.
  Future<void> removeVehicles(Set<String> vehicleIds) async {
    if (vehicleIds.isEmpty) return;
    bool gone(String id) => vehicleIds.contains(id);
    await _commit(() => _removeWhere(gone));
    await _queue.run(() => _pruneQuarantine(gone));
  }

  bool _removeWhere(bool Function(String vehicleId) gone) {
    int count() =>
        _records.length +
        _reminders.length +
        _profiles.length +
        _promptDismissed.length;
    final before = count();
    _records.removeWhere((r) => gone(r.vehicleId));
    _reminders.removeWhere((r) => gone(r.vehicleId));
    _profiles.removeWhere((id, _) => gone(id));
    _promptDismissed.removeWhere(gone);
    return count() != before;
  }

  /// Drops set-aside items that name a vehicle [gone] says is gone. Ones
  /// with no readable vehicle stay until [clearAll].
  Future<void> _pruneQuarantine(bool Function(String vehicleId) gone) async {
    try {
      final existing = await store.read(_quarantineKey);
      if (existing is! List) return;
      bool names(Object? entry) {
        final item = entry is Map ? entry['item'] : null;
        final id = item is Map ? item['vehicleId'] : null;
        return id is String && gone(id);
      }

      final kept = [
        for (final e in existing)
          if (!names(e)) e,
      ];
      if (kept.length == existing.length) return;
      if (kept.isEmpty) {
        await store.delete(_quarantineKey);
      } else {
        await store.write(_quarantineKey, kept);
      }
    } catch (e) {
      // Tried again the next time the app opens (see [bindScanner]).
      debugPrint('Set-aside service items not removed: $e');
    }
  }

  /// Removes what is still kept for vehicles the person removed from the
  /// garage ([VehicleRepository.removedIds]) – left behind when deleting it
  /// failed at the time, or the app closed in between. Only removed vehicles
  /// count: one that is merely missing (set aside as unreadable, or in a
  /// garage that could not be read) never costs its history.
  void _pruneOrphans(VehicleRepository vehicles) {
    if (!loaded || loadProblem == LoadProblem.unreadable) return;
    final gone = vehicles.removedIds.difference({
      for (final v in vehicles.vehicles) v.id,
    });
    unawaited(
      removeVehicles(gone).catchError((Object e) {
        debugPrint('Records of removed vehicles not removed yet: $e');
      }),
    );
  }

  /// Removes everything kept on this phone, including unreadable items set
  /// aside for support.
  Future<void> clearAll() => _queue.run(() async {
    _odometerTimer?.cancel();
    _odometerTimer = null;
    await store.delete(storageKey);
    await store.delete(_quarantineKey);
    _records.clear();
    _reminders.clear();
    _profiles.clear();
    _promptDismissed.clear();
    _odometerDirty = false;
    quarantinedCount = 0;
    loadProblem = null;
    _notify();
    _reconsider();
  });

  // ------------------------------------------------------------ internals

  Reminder? _reminderFor(ServiceRecord record) {
    for (final r in _reminders) {
      if (r.vehicleId == record.vehicleId &&
          r.matches(record.type, record.title)) {
        return r;
      }
    }
    return null;
  }

  ServiceRecord? _latestWhere(
    String vehicleId,
    bool Function(ServiceRecord) test,
  ) {
    ServiceRecord? latest;
    for (final r in _records) {
      if (r.vehicleId != vehicleId || !test(r)) continue;
      // Same day: the one logged later counts as the latest.
      if (latest == null || !r.date.isBefore(latest.date)) latest = r;
    }
    return latest;
  }

  /// Moves [reminder] on from [record] if no later service of its kind is
  /// logged.
  void _reschedule(Reminder reminder, ServiceRecord record) {
    final later = _records.any(
      (r) =>
          r.id != record.id &&
          r.vehicleId == record.vehicleId &&
          reminder.matches(r.type, r.title) &&
          r.date.isAfter(record.date),
    );
    if (later) return;
    final i = _reminders.indexWhere((r) => r.id == reminder.id);
    if (i >= 0) _reminders[i] = _scheduleFrom(reminder, record);
  }

  /// [reminder] with its last service's date, and when it gives nothing to
  /// schedule from, scheduled from that service.
  Reminder _withHistory(Reminder reminder) {
    final last = lastServiceFor(reminder);
    if (last == null) return reminder;
    return reminder.isScheduled
        ? reminder.copyWith(lastDone: last.date)
        : _scheduleFrom(reminder, last);
  }

  /// Next due = done + the repeat interval, by date and by odometer. A limit
  /// with no interval (or no odometer on the service) is left unset rather
  /// than guessed.
  Reminder _scheduleFrom(Reminder reminder, ServiceRecord done) {
    final months = reminder.repeatMonths;
    final every = reminder.repeatKm;
    final km = done.odometerKm;
    return Reminder(
      id: reminder.id,
      vehicleId: reminder.vehicleId,
      type: reminder.type,
      title: reminder.title,
      enabled: reminder.enabled,
      repeatMonths: months,
      repeatKm: every,
      lastDone: done.date,
      dueDate: months == null ? null : CareDates.addMonths(done.date, months),
      dueOdometerKm: every == null || km == null ? null : km + every,
    );
  }

  /// A service's odometer becomes the vehicle's when it is higher.
  void _absorbOdometer(ServiceRecord record) {
    final km = record.odometerKm;
    if (km == null) return;
    final p = profileFor(record.vehicleId);
    if (p.odometerKm != null && km <= p.odometerKm!) return;
    final now = _clock();
    final today = CareDates.daysBetween(record.date, now) == 0;
    _profiles[record.vehicleId] = p.copyWith(
      odometerKm: km,
      odometerAt: today ? now : record.date,
      source: OdometerSource.manual,
    );
  }

  static String? _clean(String? s) {
    final t = s?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  Map<String, Object?> _toJson() => {
    'schemaVersion': schemaVersion,
    'records': [for (final r in _records) r.toJson()],
    'reminders': [for (final r in _reminders) r.toJson()],
    'profiles': [for (final p in _profiles.values) p.toJson()],
    'dismissedPrompts': _promptDismissed.toList(),
  };

  Future<void> _persist() async {
    final doc = _toJson();
    _odometerDirty = false;
    try {
      await store.write(storageKey, doc);
    } catch (_) {
      _odometerDirty = true;
      rethrow;
    }
  }

  /// Applies [change] and writes it. If the write fails everything is put
  /// back, so what the app shows always matches what is on the phone, and
  /// the error is passed to the caller. A log that could not be opened is
  /// read first, and nothing is written while it still cannot be.
  Future<void> _commit(bool Function() change) => _queue.run(() async {
    final reloaded = await _ensureWritable();
    final records = List.of(_records);
    final reminders = List.of(_reminders);
    final profiles = Map.of(_profiles);
    final dismissed = Set.of(_promptDismissed);
    if (!change()) {
      if (reloaded) _notify();
      return;
    }
    try {
      await _persist();
    } catch (_) {
      _records
        ..clear()
        ..addAll(records);
      _reminders
        ..clear()
        ..addAll(reminders);
      _profiles
        ..clear()
        ..addAll(profiles);
      _promptDismissed
        ..clear()
        ..addAll(dismissed);
      if (reloaded) _notify();
      rethrow;
    }
    _notify();
    // The saved odometer may have changed what the car's reading means.
    _reconsider();
  });

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _unbind?.call();
    _unbind = null;
    _saveOdometerNow();
    _disposed = true;
    super.dispose();
  }
}

enum _VinState { notRead, reading, read }

enum _Identity {
  /// Its VIN is being read.
  checking,

  /// The vehicle in use: its VIN matches, or the person said so.
  same,

  /// Not the vehicle in use: its VIN differs, or the person said so.
  different,

  /// Nothing to tell by: judged by its odometer.
  unknown,
}

enum _Verdict { take, ask, ignore }

/// What is known about the car on one real connection.
class _CarSession {
  _CarSession(this.link);

  /// The connection's session (or link), to tell connections apart.
  final Object? link;

  _VinState vinState = _VinState.notRead;

  /// The car's VIN, when it reported one.
  String? vin;

  /// Moves on when the scanner turns out to be in a different car, so a
  /// VIN read for the last one is not taken for this one.
  int generation = 0;

  /// What the person said, per garage vehicle: true "this is it", false
  /// "not this car".
  final Map<String, bool> answers = {};

  /// The car's latest odometer reading, and when it came.
  double? km;
  DateTime? kmAt;

  void forgetIdentity() {
    generation++;
    vinState = _VinState.notRead;
    vin = null;
    answers.clear();
  }
}
