import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

/// The agreed metric keys and the category each belongs to.
const _categories = <String, MetricCategory>{
  'speed': MetricCategory.driving,
  'odometer': MetricCategory.driving,
  'rpm': MetricCategory.engine,
  'engine_load': MetricCategory.engine,
  'absolute_load': MetricCategory.engine,
  'timing_advance': MetricCategory.engine,
  'run_time': MetricCategory.engine,
  'demand_torque': MetricCategory.engine,
  'actual_torque': MetricCategory.engine,
  'engine_torque': MetricCategory.engine,
  'engine_power': MetricCategory.engine,
  'coolant_temp': MetricCategory.temperatures,
  'oil_temp': MetricCategory.temperatures,
  'intake_air_temp': MetricCategory.temperatures,
  'ambient_temp': MetricCategory.temperatures,
  'catalyst_temp_b1s1': MetricCategory.temperatures,
  'catalyst_temp_b2s1': MetricCategory.temperatures,
  'fuel_level': MetricCategory.fuel,
  'fuel_rate': MetricCategory.fuel,
  'fuel_flow': MetricCategory.fuel,
  'fuel_economy': MetricCategory.fuel,
  'stft_b1': MetricCategory.fuel,
  'ltft_b1': MetricCategory.fuel,
  'stft_b2': MetricCategory.fuel,
  'ltft_b2': MetricCategory.fuel,
  'fuel_pressure': MetricCategory.fuel,
  'fuel_rail_pressure_rel': MetricCategory.fuel,
  'fuel_rail_gauge_pressure': MetricCategory.fuel,
  'fuel_rail_abs_pressure': MetricCategory.fuel,
  'commanded_lambda': MetricCategory.fuel,
  'fuel_system_status': MetricCategory.fuel,
  'ethanol_percent': MetricCategory.fuel,
  'injection_timing': MetricCategory.fuel,
  'throttle': MetricCategory.air,
  'relative_throttle': MetricCategory.air,
  'throttle_b': MetricCategory.air,
  'commanded_throttle': MetricCategory.air,
  'pedal_d': MetricCategory.air,
  'pedal_e': MetricCategory.air,
  'relative_pedal': MetricCategory.air,
  'maf': MetricCategory.air,
  'intake_map': MetricCategory.air,
  'baro_pressure': MetricCategory.air,
  'boost_pressure': MetricCategory.air,
  'module_voltage': MetricCategory.electrical,
  'adapter_voltage': MetricCategory.electrical,
  'hybrid_battery_life': MetricCategory.electrical,
  'o2_b1s1_voltage': MetricCategory.emissions,
  'o2_b1s2_voltage': MetricCategory.emissions,
  'commanded_egr': MetricCategory.emissions,
  'egr_error': MetricCategory.emissions,
  'evap_purge': MetricCategory.emissions,
  'evap_vapor_pressure': MetricCategory.emissions,
  'distance_since_clear': MetricCategory.sinceCleared,
  'warmups_since_clear': MetricCategory.sinceCleared,
  'time_since_clear': MetricCategory.sinceCleared,
  'distance_with_mil': MetricCategory.sinceCleared,
  'time_with_mil': MetricCategory.sinceCleared,
  'fuel_type': MetricCategory.vehicle,
  'obd_standard': MetricCategory.vehicle,
  'reference_torque': MetricCategory.vehicle,
  'trip_distance': MetricCategory.trip,
  'trip_duration': MetricCategory.trip,
  'trip_moving_time': MetricCategory.trip,
  'trip_idle_time': MetricCategory.trip,
  'trip_avg_speed': MetricCategory.trip,
  'trip_max_speed': MetricCategory.trip,
  'trip_max_rpm': MetricCategory.trip,
  'trip_fuel_used': MetricCategory.trip,
  'trip_avg_economy': MetricCategory.trip,
};

/// Unit and decimals of every mode 01 parameter, as agreed with the PID
/// definitions (SAE J1979).
const _pidFormats = <String, (String, int)>{
  'engine_load': ('%', 0),
  'coolant_temp': ('°C', 0),
  'intake_map': ('kPa', 0),
  'rpm': ('rpm', 0),
  'speed': ('km/h', 0),
  'intake_air_temp': ('°C', 0),
  'maf': ('g/s', 1),
  'throttle': ('%', 0),
  'run_time': ('s', 0),
  'fuel_level': ('%', 0),
  'module_voltage': ('V', 1),
  'ambient_temp': ('°C', 0),
  'oil_temp': ('°C', 0),
  'fuel_system_status': ('', 0),
  'stft_b1': ('%', 1),
  'ltft_b1': ('%', 1),
  'stft_b2': ('%', 1),
  'ltft_b2': ('%', 1),
  'fuel_pressure': ('kPa', 0),
  'timing_advance': ('°', 1),
  'o2_b1s1_voltage': ('V', 2),
  'o2_b1s2_voltage': ('V', 2),
  'obd_standard': ('', 0),
  'distance_with_mil': ('km', 0),
  'fuel_rail_pressure_rel': ('kPa', 0),
  'fuel_rail_gauge_pressure': ('MPa', 1),
  'commanded_egr': ('%', 0),
  'egr_error': ('%', 0),
  'evap_purge': ('%', 0),
  'warmups_since_clear': ('', 0),
  'distance_since_clear': ('km', 0),
  'evap_vapor_pressure': ('Pa', 0),
  'baro_pressure': ('kPa', 0),
  'catalyst_temp_b1s1': ('°C', 0),
  'catalyst_temp_b2s1': ('°C', 0),
  'absolute_load': ('%', 0),
  'commanded_lambda': ('λ', 2),
  'relative_throttle': ('%', 0),
  'throttle_b': ('%', 0),
  'pedal_d': ('%', 0),
  'pedal_e': ('%', 0),
  'commanded_throttle': ('%', 0),
  'time_with_mil': ('min', 0),
  'time_since_clear': ('min', 0),
  'fuel_type': ('', 0),
  'ethanol_percent': ('%', 0),
  'fuel_rail_abs_pressure': ('MPa', 1),
  'relative_pedal': ('%', 0),
  'hybrid_battery_life': ('%', 0),
  'injection_timing': ('°', 1),
  'fuel_rate': ('L/h', 1),
  'demand_torque': ('%', 0),
  'actual_torque': ('%', 0),
  'reference_torque': ('Nm', 0),
  'odometer': ('km', 1),
};

const _calculatedKeys = {
  'boost_pressure',
  'fuel_flow',
  'fuel_economy',
  'engine_torque',
  'engine_power',
  'trip_distance',
  'trip_duration',
  'trip_moving_time',
  'trip_idle_time',
  'trip_avg_speed',
  'trip_max_speed',
  'trip_max_rpm',
  'trip_fuel_used',
  'trip_avg_economy',
};

const _monitorKeys = [
  'misfire',
  'fuel_system',
  'components',
  'catalyst',
  'heated_catalyst',
  'evap_system',
  'secondary_air',
  'ac_refrigerant',
  'o2_sensor',
  'o2_sensor_heater',
  'egr_vvt',
  'nmhc_catalyst',
  'nox_scr',
  'boost_pressure',
  'exhaust_gas_sensor',
  'pm_filter',
];

int _words(String s) => s.trim().split(RegExp(r'\s+')).length;

/// Words that would mean the copy is not Australian English or not finished.
final _offCopy = RegExp(
  r'\b(gasoline|gas pedal|liters?|colou?r ?coded|color|vapor|tires?|center|'
  r'kilometers?|centimeters?|mph|psi|aluminum|TODO|TBD|lorem|coming soon)\b|°F',
  caseSensitive: false,
);

void main() {
  group('Every agreed metric has knowledge', () {
    test('each key has an entry in its agreed category', () {
      for (final MapEntry(:key, :value) in _categories.entries) {
        final info = MetricCatalog.forKey(key);
        expect(info, isNotNull, reason: key);
        expect(info!.key, key);
        expect(info.category, value, reason: key);
      }
    });

    test('and nothing else is in the catalogue', () {
      expect(MetricCatalog.all.map((m) => m.key).toSet(), _categories.keys);
      expect(MetricCatalog.all, hasLength(_categories.length));
    });

    test('unknown keys have no entry rather than a guess', () {
      expect(MetricCatalog.forKey('made_up'), isNull);
      expect(MetricCatalog.statusOf('made_up', 1), MetricStatus.unknown);
    });

    test('vehicle readings use the agreed units and decimals', () {
      for (final MapEntry(:key, value: (unit, decimals))
          in _pidFormats.entries) {
        final info = MetricCatalog.forKey(key)!;
        expect(info.unit, unit, reason: key);
        expect(info.decimals, decimals, reason: key);
      }
    });

    test('match the parameter definitions the app already has', () {
      for (final def in Pids.all.values) {
        final info = MetricCatalog.forKey(def.key);
        if (info == null || info.unit.isEmpty) continue;
        expect(info.unit, def.unit, reason: def.key);
        expect(info.decimals, def.decimals, reason: def.key);
      }
      // The thirteen parameters that existed before the catalogue.
      for (final pid in [...Pids.dashboard, ...Pids.extras]) {
        expect(MetricCatalog.forKey(Pids.all[pid]!.key), isNotNull);
      }
    });

    test('only app-made values are marked calculated, with an explanation', () {
      for (final m in MetricCatalog.all) {
        expect(m.calculated, _calculatedKeys.contains(m.key), reason: m.key);
        if (m.calculated) {
          expect(m.howCalculated?.trim(), isNotEmpty, reason: m.key);
        } else {
          expect(m.howCalculated, isNull, reason: m.key);
        }
      }
      // Battery at the port is measured by the scanner, not worked out.
      expect(MetricCatalog.forKey('adapter_voltage')!.calculated, isFalse);
    });
  });

  group('Copy', () {
    test('every text field is filled in, in plain sentences', () {
      for (final m in MetricCatalog.all) {
        for (final text in [m.title, m.shortTitle]) {
          expect(text.trim(), isNotEmpty, reason: m.key);
          expect(text, isNot(endsWith('.')), reason: m.key);
        }
        for (final text in [m.whatItIs, m.typical, m.whenToWorry]) {
          expect(text.trim(), isNotEmpty, reason: m.key);
          expect(text.trim(), endsWith('.'), reason: '${m.key}: $text');
          expect(text, isNot(contains('  ')), reason: m.key);
        }
      }
    });

    test('roughly 40–90 words per metric across the three fields', () {
      for (final m in MetricCatalog.all) {
        final n =
            _words(m.whatItIs) + _words(m.typical) + _words(m.whenToWorry);
        expect(n, inInclusiveRange(40, 90), reason: '${m.key}: $n words');
      }
    });

    test('titles are sentence case', () {
      for (final m in MetricCatalog.all) {
        final words = m.title.split(' ');
        expect(words.first[0], words.first[0].toUpperCase(), reason: m.key);
        for (final w in words.skip(1)) {
          // Later words start lower case unless they are acronyms (EGR, B).
          final capitalised = w[0] != w[0].toLowerCase();
          if (capitalised) expect(w, w.toUpperCase(), reason: m.title);
        }
      }
    });

    test('is Australian English with nothing left unfinished', () {
      final texts = [
        for (final m in MetricCatalog.all) ...[
          m.title,
          m.shortTitle,
          m.whatItIs,
          m.typical,
          m.whenToWorry,
          ?m.howCalculated,
          ?m.appliesTo,
        ],
        for (final m in MonitorCatalog.all) ...[
          m.name,
          m.whatItChecks,
          m.whyNotReady,
        ],
        MonitorCatalog.aboutReadiness,
        for (final c in MetricCategory.values) ...[c.label, c.blurb],
      ];
      for (final t in texts) {
        expect(_offCopy.hasMatch(t), isFalse, reason: t);
      }
    });

    test('coolant advice is safety-first', () {
      final coolant = MetricCatalog.forKey('coolant_temp')!;
      expect(coolant.whenToWorry, contains('110°C'));
      expect(coolant.whenToWorry, contains('radiator cap'));
      expect(coolant.whenToWorry, contains('pull over'));
    });

    test('fuel trims explain the jargon once', () {
      expect(
        MetricCatalog.forKey('stft_b1')!.whatItIs,
        contains('adding or removing fuel'),
      );
    });
  });

  group('Limits', () {
    List<(String, MetricLimits)> allLimits() => [
      for (final m in MetricCatalog.all) ...[
        (m.key, m.limits),
        if (m.whenRunning case final l?) ('${m.key} running', l),
        if (m.whenEngineOff case final l?) ('${m.key} off', l),
      ],
    ];

    test('typical bands have both edges, low before high', () {
      for (final (name, l) in allLimits()) {
        expect(l.typicalMin == null, l.typicalMax == null, reason: name);
        if (l.hasTypicalBand) {
          expect(l.typicalMin!, lessThan(l.typicalMax!), reason: name);
        }
      }
    });

    test('thresholds are ordered alert < caution < caution < alert', () {
      for (final (name, l) in allLimits()) {
        final ordered = [
          l.alertBelow,
          l.cautionBelow,
          l.cautionAbove,
          l.alertAbove,
        ].whereType<double>().toList();
        for (var i = 1; i < ordered.length; i++) {
          expect(ordered[i - 1], lessThan(ordered[i]), reason: name);
        }
      }
    });

    test('typical bands sit inside the caution thresholds', () {
      for (final (name, l) in allLimits()) {
        if (!l.hasTypicalBand) continue;
        final low = l.cautionBelow ?? l.alertBelow;
        final high = l.cautionAbove ?? l.alertAbove;
        if (low != null) {
          expect(l.typicalMin!, greaterThanOrEqualTo(low), reason: name);
        }
        if (high != null) {
          expect(l.typicalMax!, lessThanOrEqualTo(high), reason: name);
        }
      }
    });

    test('engine-state limits only exist where the engine state matters', () {
      for (final m in MetricCatalog.all) {
        if (m.whenRunning != null || m.whenEngineOff != null) {
          expect(m.dependsOnEngineRunning, isTrue, reason: m.key);
        }
      }
    });

    test('related keys point at other real metrics', () {
      for (final m in MetricCatalog.all) {
        expect(m.relatedKeys, isNotEmpty, reason: m.key);
        expect(m.relatedKeys.toSet(), hasLength(m.relatedKeys.length));
        for (final k in m.relatedKeys) {
          expect(k, isNot(m.key));
          expect(MetricCatalog.forKey(k), isNotNull, reason: '${m.key} → $k');
        }
      }
    });
  });

  group('Categories', () {
    test('have labels and one-sentence blurbs', () {
      for (final c in MetricCategory.values) {
        expect(c.label.trim(), isNotEmpty);
        expect(c.blurb, endsWith('.'));
        expect('.'.allMatches(c.blurb), hasLength(1), reason: c.blurb);
      }
      expect(MetricCategory.air.label, 'Air & throttle');
      expect(MetricCategory.sinceCleared.label, 'Since codes were cleared');
    });

    test('all is grouped in display order, and every group has metrics', () {
      final grouped = [
        for (final c in MetricCategory.values) ...MetricCatalog.inCategory(c),
      ];
      expect(MetricCatalog.all, grouped);
      for (final c in MetricCategory.values) {
        final inside = MetricCatalog.inCategory(c);
        expect(inside, isNotEmpty, reason: c.name);
        expect(inside.every((m) => m.category == c), isTrue);
      }
      expect(
        MetricCatalog.inCategory(MetricCategory.driving).first.key,
        'speed',
      );
      expect(MetricCatalog.inCategory(MetricCategory.engine).first.key, 'rpm');
    });

    test('lists cannot be changed by callers', () {
      expect(
        () => MetricCatalog.all.add(MetricCatalog.all.first),
        throwsUnsupportedError,
      );
      expect(
        () => MetricCatalog.inCategory(MetricCategory.trip).clear(),
        throwsUnsupportedError,
      );
    });
  });

  group('statusOf', () {
    MetricStatus s(String key, double v, {bool? running}) =>
        MetricCatalog.statusOf(key, v, engineRunning: running);

    test('coolant follows the dashboard (110°C) and health score (115°C)', () {
      expect(s('coolant_temp', 20), MetricStatus.typical);
      expect(s('coolant_temp', 92), MetricStatus.typical);
      expect(s('coolant_temp', 110), MetricStatus.typical, reason: 'exclusive');
      expect(s('coolant_temp', 111), MetricStatus.unusual);
      expect(s('coolant_temp', 115), MetricStatus.unusual);
      expect(s('coolant_temp', 116), MetricStatus.alert);
    });

    test('fuel trims: unusual beyond ±10%, long-term alert beyond ±25%', () {
      expect(s('ltft_b1', 3.1), MetricStatus.typical);
      expect(s('ltft_b1', -9.4), MetricStatus.typical);
      expect(s('ltft_b1', 12.5), MetricStatus.unusual);
      expect(s('ltft_b2', -18), MetricStatus.unusual);
      expect(s('ltft_b1', 26.6), MetricStatus.alert);
      expect(s('ltft_b2', -30), MetricStatus.alert);
      expect(s('stft_b1', 15.6), MetricStatus.unusual);
      // Short-term trim has no alert level: it swings by design.
      expect(s('stft_b1', 40), MetricStatus.unusual);
    });

    test('readings that need a running engine are not judged when off', () {
      expect(s('stft_b1', 15.6, running: false), MetricStatus.unknown);
      expect(s('stft_b1', 15.6, running: true), MetricStatus.unusual);
      // The learned trim is remembered with the engine off.
      expect(s('ltft_b1', 30, running: false), MetricStatus.alert);
    });

    test('battery voltage with the engine running', () {
      expect(s('module_voltage', 14.2, running: true), MetricStatus.typical);
      expect(s('module_voltage', 12.6, running: true), MetricStatus.unusual);
      expect(s('module_voltage', 11.5, running: true), MetricStatus.alert);
      expect(s('adapter_voltage', 15.3, running: true), MetricStatus.alert);
    });

    test('battery voltage with the engine off', () {
      expect(s('module_voltage', 12.6, running: false), MetricStatus.typical);
      expect(s('module_voltage', 14.2, running: false), MetricStatus.typical);
      expect(s('module_voltage', 12.2, running: false), MetricStatus.unusual);
      expect(s('adapter_voltage', 11.6, running: false), MetricStatus.alert);
    });

    test('battery voltage with the engine state unknown flags only '
        'what is abnormal either way', () {
      // 12.9 V: low for a running engine, fine for a resting battery.
      expect(s('module_voltage', 12.9), MetricStatus.typical);
      // 12.3 V: a low resting battery, or not charging – unusual either way.
      expect(s('module_voltage', 12.3), MetricStatus.unusual);
      expect(s('adapter_voltage', 11.7), MetricStatus.alert);
      expect(s('adapter_voltage', 15.4), MetricStatus.alert);
    });

    test('matches the battery test and health score boundaries for voltage, '
        'judged as shown (to 0.1 V)', () {
      // BatteryThresholds, shared through VoltageLevel: running under 13.0 V
      // is low, under 12.6 V not charging, over 15.0 V too high; engine off
      // under 12.4 V is low, under 11.9 V flat. The full sweep is in
      // test/vehicle/voltage_thresholds_test.dart.
      expect(s('module_voltage', 13.0, running: true), MetricStatus.typical);
      expect(s('module_voltage', 12.95, running: true), MetricStatus.typical);
      expect(s('module_voltage', 12.94, running: true), MetricStatus.unusual);
      expect(s('module_voltage', 12.6, running: true), MetricStatus.unusual);
      expect(s('module_voltage', 12.54, running: true), MetricStatus.alert);
      expect(s('module_voltage', 15.04, running: true), MetricStatus.typical);
      expect(s('module_voltage', 15.05, running: true), MetricStatus.alert);
      expect(s('module_voltage', 12.35, running: false), MetricStatus.typical);
      expect(s('module_voltage', 12.34, running: false), MetricStatus.unusual);
      expect(s('module_voltage', 11.85, running: false), MetricStatus.unusual);
      expect(s('module_voltage', 11.84, running: false), MetricStatus.alert);
    });

    test('counters with the check-engine light on flag anything above 0', () {
      expect(s('distance_with_mil', 0), MetricStatus.typical);
      expect(s('distance_with_mil', 12), MetricStatus.unusual);
      expect(s('time_with_mil', 3), MetricStatus.unusual);
    });

    test('no verdict without limits or a real number', () {
      expect(s('rpm', 7200), MetricStatus.unknown);
      expect(s('odometer', 123456), MetricStatus.unknown);
      expect(s('fuel_type', 1), MetricStatus.unknown);
      expect(s('coolant_temp', double.nan), MetricStatus.unknown);
      expect(s('coolant_temp', double.infinity), MetricStatus.unknown);
      expect(MetricCatalog.forKey('rpm')!.hasThresholds, isFalse);
      expect(MetricCatalog.forKey('coolant_temp')!.hasThresholds, isTrue);
    });

    test('low fuel is flagged', () {
      expect(s('fuel_level', 40), MetricStatus.typical);
      expect(s('fuel_level', 8), MetricStatus.unusual);
    });

    test('limitsFor picks the engine-state limits when known', () {
      final v = MetricCatalog.forKey('module_voltage')!;
      expect(v.limitsFor(engineRunning: true).typicalMin, 13.5);
      expect(v.limitsFor(engineRunning: false).typicalMax, 12.8);
      expect(v.limitsFor().cautionBelow, 12.4);
      final c = MetricCatalog.forKey('coolant_temp')!;
      expect(c.limitsFor(engineRunning: true).cautionAbove, 110);
    });
  });

  test('isEngineRunning uses the health score threshold', () {
    expect(MetricCatalog.isEngineRunning(null), isNull);
    expect(MetricCatalog.isEngineRunning(double.nan), isNull);
    expect(MetricCatalog.isEngineRunning(0), isFalse);
    expect(MetricCatalog.isEngineRunning(400), isFalse);
    expect(MetricCatalog.isEngineRunning(780), isTrue);
  });

  group('Readiness monitors', () {
    test('every monitor key has knowledge', () {
      for (final key in _monitorKeys) {
        final m = MonitorCatalog.forKey(key);
        expect(m, isNotNull, reason: key);
        expect(m!.key, key);
        for (final t in [m.name, m.whatItChecks, m.whyNotReady]) {
          expect(t.trim(), isNotEmpty, reason: key);
        }
        expect(m.whatItChecks, endsWith('.'));
        expect(m.whyNotReady, endsWith('.'));
      }
      expect(
        MonitorCatalog.all.map((m) => m.key).toSet(),
        _monitorKeys.toSet(),
      );
      expect(MonitorCatalog.all, hasLength(_monitorKeys.length));
      expect(MonitorCatalog.forKey('made_up'), isNull);
    });

    test('explain that not ready is normal after a battery change and why '
        'used-car buyers care', () {
      const t = MonitorCatalog.aboutReadiness;
      expect(t, contains('battery'));
      expect(t, contains('cleared'));
      expect(t, contains('not that it failed'));
      expect(t, contains('used car'));
    });

    test('every monitor the scanner decodes has an explanation', () {
      for (final m in ReadinessMonitor.values) {
        expect(MonitorCatalog.forKey(m.key), isNotNull, reason: m.key);
      }
    });
  });
}
