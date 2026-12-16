import 'package:flutter/foundation.dart';

/// Whether the car plugged into a real scanner is a given garage vehicle, as
/// far as is known (see `VehicleCareRepository.carMatchFor`).
enum CarMatch {
  /// Its VIN matches the one saved for the vehicle, or the person said it
  /// is that vehicle.
  same,

  /// Its VIN is another car's, or the person said it is not that vehicle.
  different,

  /// Nothing to tell by: no VIN to compare (or it is still being read), no
  /// answer from the person, or no real scanner connected.
  unknown,
}

/// What [CarCheck] asks about the car plugged in.
enum CarCheckKind {
  /// It is not clear the car is the vehicle in use, so its odometer reading
  /// waits for the person to say it is.
  confirm,

  /// Its VIN says it is a different car, so its odometer is never saved to
  /// the vehicle in use.
  otherCar,
}

/// A question about the car plugged into a real scanner, for one connection:
/// is it the vehicle chosen in the garage? Nothing the car reports is saved
/// to a vehicle until this is settled.
@immutable
class CarCheck {
  const CarCheck.confirm({
    required this.vehicleId,
    required double this.km,
    required this.at,
    this.savedKm,
  }) : kind = CarCheckKind.confirm,
       matchingVehicleId = null;

  const CarCheck.otherCar({
    required this.vehicleId,
    required this.at,
    this.matchingVehicleId,
  }) : kind = CarCheckKind.otherCar,
       km = null,
       savedKm = null;

  final CarCheckKind kind;

  /// The vehicle in use when the car was checked.
  final String vehicleId;

  /// What the car's odometer reads ([CarCheckKind.confirm] only).
  final double? km;

  /// The odometer saved for [vehicleId] when asked, if there is one.
  final double? savedKm;

  /// When the car said so.
  final DateTime at;

  /// A garage vehicle whose saved VIN is the car's ([CarCheckKind.otherCar]
  /// only), so the person can switch to it.
  final String? matchingVehicleId;

  /// Whether [other] asks the same thing, to the kilometre the screens show.
  bool asks(CarCheck? other) =>
      other != null &&
      other.kind == kind &&
      other.vehicleId == vehicleId &&
      other.km?.floor() == km?.floor() &&
      other.savedKm?.floor() == savedKm?.floor() &&
      other.matchingVehicleId == matchingVehicleId;
}
