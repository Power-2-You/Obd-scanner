import 'package:flutter/foundation.dart';

import 'service_type.dart';

export 'service_type.dart';

/// Where the odometer reading came from.
enum OdometerSource {
  /// Typed in, or taken from a logged service.
  manual,

  /// Reported by the car through a real (never a simulated) scanner.
  readFromCar,
}

/// One service, repair or renewal done on a vehicle. Kept only on this phone.
@immutable
class ServiceRecord {
  const ServiceRecord({
    required this.id,
    required this.vehicleId,
    required this.type,
    required this.date,
    this.odometerKm,
    this.cost,
    this.workshop,
    this.notes,
    this.title,
  });

  final String id;
  final String vehicleId;
  final ServiceType type;

  /// The day it was done (no time of day).
  final DateTime date;
  final double? odometerKm;

  /// What it cost, in Australian dollars.
  final double? cost;
  final String? workshop;
  final String? notes;

  /// What was done, for [ServiceType.other] ("Timing belt").
  final String? title;

  /// [title] for "other" entries that have one, else the type's label.
  String get displayTitle => _customTitle(type, title) ?? type.label;

  ServiceRecord copyWith({
    ServiceType? type,
    DateTime? date,
    double? odometerKm,
    double? cost,
    String? workshop,
    String? notes,
    String? title,
    bool clearOdometer = false,
    bool clearCost = false,
  }) => ServiceRecord(
    id: id,
    vehicleId: vehicleId,
    type: type ?? this.type,
    date: date ?? this.date,
    odometerKm: clearOdometer ? null : (odometerKm ?? this.odometerKm),
    cost: clearCost ? null : (cost ?? this.cost),
    workshop: workshop ?? this.workshop,
    notes: notes ?? this.notes,
    title: title ?? this.title,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'vehicleId': vehicleId,
    'type': type.name,
    'date': _dayToJson(date),
    'odometerKm': odometerKm,
    'cost': cost,
    'workshop': workshop,
    'notes': notes,
    'title': title,
  };

  /// Throws [FormatException] without an id, vehicle or date; every other
  /// field is optional and an unreadable one is dropped.
  factory ServiceRecord.fromJson(Map<String, dynamic> j) => ServiceRecord(
    id: _requiredText(j, 'id'),
    vehicleId: _requiredText(j, 'vehicleId'),
    type: ServiceType.fromName(j['type']),
    date: _dayFromJson(j['date']) ?? (throw const FormatException('no date')),
    odometerKm: _positiveNumber(j['odometerKm']),
    cost: _nonNegativeNumber(j['cost']),
    workshop: _optionalText(j['workshop']),
    notes: _optionalText(j['notes']),
    title: _optionalText(j['title']),
  );
}

/// When something is next due, by date and/or odometer – whichever comes
/// first – and how often it repeats. Kept only on this phone.
@immutable
class Reminder {
  const Reminder({
    required this.id,
    required this.vehicleId,
    required this.type,
    this.dueDate,
    this.dueOdometerKm,
    this.repeatMonths,
    this.repeatKm,
    this.lastDone,
    this.enabled = true,
    this.title,
  });

  final String id;
  final String vehicleId;
  final ServiceType type;
  final DateTime? dueDate;
  final double? dueOdometerKm;

  /// After it is done, the next one is due this many months later…
  final int? repeatMonths;

  /// …or this many kilometres later, whichever comes first.
  final int? repeatKm;

  /// When it was last done, from the service log.
  final DateTime? lastDone;

  /// Off: kept, but not shown in "Up next".
  final bool enabled;

  /// What it is for, for [ServiceType.other] ("Timing belt").
  final String? title;

  String get displayTitle => _customTitle(type, title) ?? type.label;

  bool get isScheduled => dueDate != null || dueOdometerKm != null;

  /// Whether a [ServiceRecord] of [recordType] / [recordTitle] is this
  /// reminder's service. "Other" reminders match by name.
  bool matches(ServiceType recordType, String? recordTitle) {
    if (recordType != type) return false;
    if (type != ServiceType.other) return true;
    return _key(_customTitle(type, title)) ==
        _key(_customTitle(type, recordTitle));
  }

  static String _key(String? s) => (s ?? '').trim().toLowerCase();

  Reminder copyWith({
    DateTime? dueDate,
    double? dueOdometerKm,
    int? repeatMonths,
    int? repeatKm,
    DateTime? lastDone,
    bool? enabled,
    String? title,
    bool clearDueDate = false,
    bool clearDueOdometer = false,
    bool clearRepeatMonths = false,
    bool clearRepeatKm = false,
  }) => Reminder(
    id: id,
    vehicleId: vehicleId,
    type: type,
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
    dueOdometerKm: clearDueOdometer
        ? null
        : (dueOdometerKm ?? this.dueOdometerKm),
    repeatMonths: clearRepeatMonths
        ? null
        : (repeatMonths ?? this.repeatMonths),
    repeatKm: clearRepeatKm ? null : (repeatKm ?? this.repeatKm),
    lastDone: lastDone ?? this.lastDone,
    enabled: enabled ?? this.enabled,
    title: title ?? this.title,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'vehicleId': vehicleId,
    'type': type.name,
    'dueDate': dueDate == null ? null : _dayToJson(dueDate!),
    'dueOdometerKm': dueOdometerKm,
    'repeatMonths': repeatMonths,
    'repeatKm': repeatKm,
    'lastDone': lastDone == null ? null : _dayToJson(lastDone!),
    'enabled': enabled,
    'title': title,
  };

  /// Throws [FormatException] without an id or vehicle; every other field is
  /// optional and an unreadable one is dropped.
  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    id: _requiredText(j, 'id'),
    vehicleId: _requiredText(j, 'vehicleId'),
    type: ServiceType.fromName(j['type']),
    dueDate: _dayFromJson(j['dueDate']),
    dueOdometerKm: _positiveNumber(j['dueOdometerKm']),
    repeatMonths: _positiveWhole(j['repeatMonths']),
    repeatKm: _positiveWhole(j['repeatKm']),
    lastDone: _dayFromJson(j['lastDone']),
    enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
    title: _optionalText(j['title']),
  );
}

/// The odometer and the tyre placard for one vehicle. Kept only on this
/// phone.
@immutable
class VehicleCareProfile {
  const VehicleCareProfile({
    required this.vehicleId,
    this.odometerKm,
    this.odometerAt,
    this.source = OdometerSource.manual,
    this.tyreFrontPsi,
    this.tyreRearPsi,
  });

  final String vehicleId;
  final double? odometerKm;

  /// When [odometerKm] was read or entered.
  final DateTime? odometerAt;
  final OdometerSource source;

  /// Recommended cold pressures from the door-jamb placard, in psi.
  final double? tyreFrontPsi;
  final double? tyreRearPsi;

  bool get hasTyrePressures => tyreFrontPsi != null || tyreRearPsi != null;

  bool get isEmpty => odometerKm == null && !hasTyrePressures;

  VehicleCareProfile copyWith({
    double? odometerKm,
    DateTime? odometerAt,
    OdometerSource? source,
    double? tyreFrontPsi,
    double? tyreRearPsi,
    bool clearOdometer = false,
    bool clearTyreFront = false,
    bool clearTyreRear = false,
  }) => VehicleCareProfile(
    vehicleId: vehicleId,
    odometerKm: clearOdometer ? null : (odometerKm ?? this.odometerKm),
    odometerAt: clearOdometer ? null : (odometerAt ?? this.odometerAt),
    source: source ?? this.source,
    tyreFrontPsi: clearTyreFront ? null : (tyreFrontPsi ?? this.tyreFrontPsi),
    tyreRearPsi: clearTyreRear ? null : (tyreRearPsi ?? this.tyreRearPsi),
  );

  Map<String, Object?> toJson() => {
    'vehicleId': vehicleId,
    'odometerKm': odometerKm,
    'odometerAt': odometerAt?.toIso8601String(),
    'source': source.name,
    'tyreFrontPsi': tyreFrontPsi,
    'tyreRearPsi': tyreRearPsi,
  };

  /// Throws [FormatException] without a vehicle; every other field is
  /// optional and an unreadable one is dropped.
  factory VehicleCareProfile.fromJson(Map<String, dynamic> j) {
    final km = _positiveNumber(j['odometerKm']);
    final at = j['odometerAt'] is String
        ? DateTime.tryParse(j['odometerAt'] as String)
        : null;
    // A reading without its date cannot be judged current, so it is kept
    // only with one.
    final hasReading = km != null && at != null;
    return VehicleCareProfile(
      vehicleId: _requiredText(j, 'vehicleId'),
      odometerKm: hasReading ? km : null,
      odometerAt: hasReading ? at : null,
      source:
          OdometerSource.values.asNameMap()[j['source']] ??
          OdometerSource.manual,
      tyreFrontPsi: _positiveNumber(j['tyreFrontPsi']),
      tyreRearPsi: _positiveNumber(j['tyreRearPsi']),
    );
  }
}

// ------------------------------------------------------------ JSON helpers

/// A user-given name for an "other" entry, or null.
String? _customTitle(ServiceType type, String? title) {
  if (type != ServiceType.other) return null;
  final t = title?.trim() ?? '';
  return t.isEmpty ? null : t;
}

/// Days are stored as plain dates ("2026-10-26"), so they never shift with
/// time zones or daylight saving.
String _dayToJson(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime? _dayFromJson(Object? v) {
  if (v is! String) return null;
  final d = DateTime.tryParse(v);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

String _requiredText(Map<String, dynamic> j, String key) {
  final v = j[key];
  if (v is String && v.isNotEmpty) return v;
  throw FormatException('missing $key');
}

String? _optionalText(Object? v) =>
    v is String && v.trim().isNotEmpty ? v : null;

double? _positiveNumber(Object? v) =>
    v is num && v.isFinite && v > 0 ? v.toDouble() : null;

double? _nonNegativeNumber(Object? v) =>
    v is num && v.isFinite && v >= 0 ? v.toDouble() : null;

int? _positiveWhole(Object? v) =>
    v is num && v.isFinite && v >= 1 ? v.round() : null;
