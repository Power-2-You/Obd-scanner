import 'package:my_garage_hero_iq/ai/ai_models.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle.dart';

import '../obd/test_support.dart';

/// A connected demo scanner on one simulator scenario: the real session,
/// fault scan and live-data controllers, with no Bluetooth and no delays.
class ScenarioRig {
  ScenarioRig(this.connection, this.faults, this.live);

  final ConnectionController connection;
  final FaultScanController faults;
  final LiveDataController live;

  DiagnosticReport snapshot({Vehicle? vehicle, TripSnapshot? trip}) =>
      ReportBuilder.snapshot(
        connection: connection,
        faults: faults,
        live: live,
        vehicle: vehicle,
        trip: trip,
      );

  static Future<ScenarioRig> start(
    SimulationScenario scenario, {
    bool scan = true,
    bool readLive = true,
  }) async {
    final log = DiagnosticLog();
    final t = SimulatedTransport(
      scenario: scenario,
      latency: Duration.zero,
      searchDelay: Duration.zero,
    );
    await t.open();
    final session = Elm327Session(
      channel: ElmChannel(transport: t, log: log),
      log: log,
    );
    await session.identify();
    await session.initialise();
    try {
      await session.discoverSupportedPids();
    } catch (_) {
      // Ignition off: the car never answers, which is the point.
    }
    final c = readyConnection(session)..transport = t;
    final faults = FaultScanController(
      connection: c,
      telemetry: Telemetry(log: log),
    );
    final live = LiveDataController(
      connection: c,
      settings: SettingsRepository(MemoryDocumentStore()),
      log: log,
    );
    if (scan) await faults.scan();
    if (readLive) {
      try {
        await live.refreshOnce();
      } catch (_) {}
    }
    return ScenarioRig(c, faults, live);
  }
}

/// A plausible half-hour drive, as the trip computer would report it.
/// [fuelEstimated]: some of its fuel came from the airflow estimate.
TripSnapshot sampleTrip({DateTime? end, bool fuelEstimated = false}) {
  final finish = end ?? DateTime(2026, 10, 26, 14, 30);
  return TripSnapshot(
    startedAt: finish.subtract(const Duration(minutes: 16, seconds: 20)),
    lastSampleAt: finish,
    duration: const Duration(minutes: 16, seconds: 20),
    movingTime: const Duration(minutes: 14, seconds: 5),
    idleTime: const Duration(minutes: 2, seconds: 15),
    distanceKm: 18.42,
    avgSpeedKmh: 78.6,
    maxSpeedKmh: 104,
    maxRpm: 2350,
    fuelUsedL: 1.42,
    fuelEstimated: fuelEstimated,
    avgEconomyL100: 7.7,
  );
}

Vehicle sampleVehicle({String? vin = 'JTFST22P800012345'}) => Vehicle(
  id: 'v-hilux',
  make: 'Toyota',
  model: 'HiLux SR5',
  year: 2019,
  engine: '2.8L turbo diesel',
  nickname: 'Work ute',
  vin: vin,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// A hand-built schema-2 report with every part filled in, for screens.
DiagnosticReport richReport({
  String dataOrigin = 'simulated',
  TripSummary? trip,
  bool withAi = false,
}) => DiagnosticReport(
  id: 'rich-1',
  createdAt: DateTime(2026, 10, 26, 14, 30),
  dataOrigin: dataOrigin,
  scannerName: 'Demo IQ (simulated)',
  scannerFamily: 'ELM327 v1.5',
  protocol: 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
  vehicleId: 'v-hilux',
  vehicle: sampleVehicle().toJson(includeVin: false),
  storedCodes: const [
    DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
    DiagnosticTroubleCode(code: 'P0420', status: DtcStatus.stored),
  ],
  pendingCodes: const [
    DiagnosticTroubleCode(code: 'P0302', status: DtcStatus.pending),
  ],
  faultScan: FaultScanState.complete,
  scannedAt: DateTime(2026, 10, 26, 14, 29),
  reportedDtcCount: 2,
  milOn: true,
  readings: const [
    ReadingSnapshot(
      key: 'rpm',
      name: 'Engine speed',
      unit: 'rpm',
      status: 'live',
      value: 812,
    ),
    ReadingSnapshot(
      key: 'speed',
      name: 'Vehicle speed',
      unit: 'km/h',
      status: 'live',
      value: 0,
    ),
    ReadingSnapshot(
      key: 'coolant_temp',
      name: 'Engine coolant temperature',
      unit: '°C',
      status: 'live',
      value: 112,
    ),
    ReadingSnapshot(
      key: 'module_voltage',
      name: 'Control module voltage',
      unit: 'V',
      status: 'live',
      value: 14.2,
      decimals: 1,
    ),
    ReadingSnapshot(
      key: 'oil_temp',
      name: 'Engine oil temperature',
      unit: '°C',
      status: 'unsupported',
    ),
    ReadingSnapshot(
      key: 'throttle',
      name: 'Throttle position',
      unit: '%',
      status: 'stale',
    ),
    ReadingSnapshot(
      key: 'fuel_system_status',
      name: 'Fuel system status',
      unit: '',
      status: 'live',
      value: 2,
      text: 'Closed loop (using oxygen sensor)',
    ),
    ReadingSnapshot(
      key: 'fuel_type',
      name: 'Fuel type',
      unit: '',
      status: 'live',
      value: 4,
      text: 'Diesel',
    ),
    ReadingSnapshot(
      key: 'odometer',
      name: 'Odometer',
      unit: 'km',
      status: 'live',
      value: 87412.3,
      decimals: 1,
    ),
    ReadingSnapshot(
      key: 'run_time',
      name: 'Run time since engine start',
      unit: 's',
      status: 'live',
      value: 754,
    ),
  ],
  readiness: ReadinessSnapshot.of(
    MonitorStatus.decode(const [0x83, 0x07, 0x65, 0x21]),
  ),
  sinceCleared: const ClearedHistory(
    warmUps: 41,
    distanceKm: 1204,
    minutes: 1860,
    milDistanceKm: 148,
    milMinutes: 312,
  ),
  freezeFrame: FreezeFrame(
    triggerCode: 'P0301',
    values: const {0x0C: 2140, 0x0D: 62, 0x05: 88, 0x03: 2, 0x1F: 754},
    readAt: DateTime(2026, 10, 26, 14, 29),
    ecu: 'ECU 7E8 (usually engine)',
  ),
  calculated: const [
    CalculatedSnapshot(
      key: 'fuel_flow',
      value: 1.6,
      unit: 'L/h',
      decimals: 1,
      estimated: true,
      source: 'Estimated from airflow – petrol engines only',
    ),
    CalculatedSnapshot(
      key: 'engine_torque',
      value: 55,
      unit: 'Nm',
      decimals: 0,
      estimated: false,
      source: 'From the engine’s actual and reference torque',
    ),
  ],
  trip: trip ?? TripSummary.of(sampleTrip()),
  health: HealthSnapshot.of(
    HealthScore.compute(
      const HealthInputs(
        milOn: true,
        storedCodes: 2,
        pendingCodes: 1,
        coolantC: 112,
        rpm: 812,
        batteryV: 14.2,
      ),
    ),
  ),
  aiQuestion: withAi ? 'Is it safe to keep driving?' : null,
  aiAnswer: withAi
      ? AiMechanicAnswer(
          summary: 'A cylinder 1 misfire is the main concern.',
          possibleCauses: const [
            PossibleCause(
              cause: 'Worn spark plug',
              likelihood: 'common',
              reasoning: 'Frequent cause.',
            ),
          ],
          nextChecks: const [
            NextCheck(step: 'Inspect the coil', who: 'workshop', why: 'Swap'),
          ],
          safetyLevel: SafetyLevel.driveWithCaution,
          safetyNotes: const ['Avoid heavy load.'],
          costOutlook: 'Usually modest.',
          unknowns: const [],
          disclaimer: AiMechanicAnswer.standardDisclaimer,
          generatedAt: DateTime(2026),
        )
      : null,
);

/// What a report written by the previous version of the app looks like on
/// disk (and in the cloud backup): no schema, no readiness, no freeze frame,
/// no trip, no health, readings without plain-English text.
Map<String, dynamic> legacyJson() => {
  'id': 'legacy-1',
  'createdAt': '2026-05-01T09:00:00.000',
  'dataOrigin': 'live',
  'scannerName': 'IQ',
  'vehicleId': 'v1',
  'vehicle': {
    'id': 'v1',
    'make': 'Mazda',
    'model': '3',
    'year': 2018,
    'engine': '',
    'nickname': '',
  },
  'scannerFamily': 'ELM327 v1.5',
  'protocol': 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
  'storedCodes': [
    {'code': 'P0301', 'status': 'stored', 'ecu': 2024, 'ecuLabel': 'ECU'},
  ],
  'pendingCodes': [],
  'faultScan': 'complete',
  'scannedAt': '2026-05-01T08:59:00.000',
  'reportedDtcCount': 1,
  'milOn': true,
  'readings': [
    {
      'key': 'rpm',
      'name': 'Engine speed',
      'unit': 'rpm',
      'status': 'live',
      'value': 820.0,
      'decimals': 0,
    },
    {
      'key': 'oil_temp',
      'name': 'Engine oil temperature',
      'unit': '°C',
      'status': 'unsupported',
      'value': null,
      'decimals': 0,
    },
  ],
  'aiQuestion': null,
  'aiAnswer': null,
  'notes': 'Rough idle when cold',
};
