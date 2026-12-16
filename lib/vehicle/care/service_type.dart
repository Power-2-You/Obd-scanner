/// What was done to a vehicle, or what a reminder is for, with the interval
/// the app suggests when you set up a reminder.
///
/// The intervals are typical figures only, never advice for a particular
/// car: [intervalNote] says where the real one is (the owner's manual, or for
/// paperwork the renewal notice), and every screen that suggests one says so.
enum ServiceType {
  oilAndFilter('Oil and filter', 'oil', km: 10000, months: 12),
  tyrePressure('Tyre pressures', 'tyre', months: 1),
  tyreRotation('Tyre rotation', 'rotation', km: 10000),
  brakes('Brakes', 'brakes', km: 20000, months: 12),
  battery('Battery', 'battery', months: 12),
  coolant('Coolant', 'coolant', km: 40000, months: 24),
  airFilter('Air filter', 'air_filter', km: 20000, months: 24),
  sparkPlugs('Spark plugs', 'spark_plugs', km: 40000),
  wheelAlignment('Wheel alignment', 'alignment', months: 12),
  registration('Rego', 'rego', months: 12),
  insurance('Insurance', 'insurance', months: 12),
  safetyCheck('Safety inspection', 'safety', months: 12),
  other('Other', 'other');

  const ServiceType(this.label, this.iconName, {int? km, int? months})
    : typicalKm = km,
      typicalMonths = months;

  /// Sentence-case name, e.g. "Oil and filter", "Rego".
  final String label;

  /// Names the glyph the garage screens draw for this type.
  final String iconName;

  /// Typical distance between services, in kilometres. Null when distance
  /// does not apply.
  final int? typicalKm;

  /// Typical time between services, in months. Null when time does not apply.
  final int? typicalMonths;

  bool get hasTypicalInterval => typicalKm != null || typicalMonths != null;

  /// Renewals rather than work on the car.
  bool get isPaperwork =>
      this == registration || this == insurance || this == safetyCheck;

  /// One plain sentence about what it covers.
  String get about => switch (this) {
    oilAndFilter => 'Engine oil and oil filter changed.',
    tyrePressure =>
      'A quick check with the tyres cold. Your IQ can top them up.',
    tyreRotation => 'Tyres swapped between positions so they wear evenly.',
    brakes => 'Pads, discs and brake fluid checked.',
    battery => 'A health test of the 12-volt battery.',
    coolant => 'Engine coolant drained and refilled.',
    airFilter => 'Engine air filter replaced.',
    sparkPlugs => 'Petrol engines. Many modern plugs last much longer.',
    wheelAlignment => 'Wheel angles set so the car tracks straight.',
    registration => 'Your registration renewal.',
    insurance => 'Your insurance renewal.',
    safetyCheck =>
      'A roadworthy, pink slip or safety certificate – whatever your state '
          'or territory asks for.',
    other => 'Anything else you want to keep track of.',
  };

  /// Where the real interval comes from. Shown wherever a typical one is
  /// suggested.
  String get intervalNote => switch (this) {
    registration || insurance => 'Usually yearly – check your renewal notice.',
    safetyCheck =>
      'Rules differ between states and territories – check your rego renewal '
          'notice.',
    _ => 'Typical – check your owner’s manual.',
  };

  /// [name] as saved. Anything unknown (e.g. written by a newer version of
  /// the app) is read as [other] rather than lost.
  static ServiceType fromName(Object? name) =>
      (name is String ? values.asNameMap()[name] : null) ?? other;
}
