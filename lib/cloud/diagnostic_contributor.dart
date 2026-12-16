import 'dart:async';

import '../core/config/app_config.dart';
import '../core/privacy/consent_repository.dart';
import '../device/connection_controller.dart';
import '../dtc/fault_scan_controller.dart';
import '../vehicle/vehicle_repository.dart';
import 'cloud_gateway.dart';

/// Sends one anonymous record per completed *real* fault scan, if – and only
/// if – the user opted in to diagnostic contributions.
///
/// Never included: VIN, nickname, account id, install id, device name or
/// anything from the demo scanner (simulated data would poison the dataset).
class DiagnosticContributor {
  DiagnosticContributor({
    required this.gateway,
    required this.consent,
    required this.faults,
    required this.connection,
    required this.vehicles,
  }) {
    faults.addListener(_onFaults);
  }

  final CloudGateway gateway;
  final ConsentRepository consent;
  final FaultScanController faults;
  final ConnectionController connection;
  final VehicleRepository vehicles;

  DateTime? _lastSent;
  int sent = 0;

  /// Builds the exact payload that would be sent. Public so the privacy
  /// screen can show users precisely what a contribution contains.
  Map<String, Object?>? buildRow() {
    if (!faults.hasResult || faults.scannedSimulated != false) return null;
    // A scan the vehicle never answered must not be contributed as "no codes".
    if (!faults.state.storedKnown) return null;
    final v = vehicles.active;
    final milOn = (faults.monitor?.milOn);
    return {
      'make': v?.make,
      'model': v?.model,
      'year': v?.year,
      'engine': (v?.engine.isEmpty ?? true) ? null : v!.engine,
      'stored_codes': [for (final c in faults.stored?.codes ?? []) c.code],
      'pending_codes': [for (final c in faults.pending?.codes ?? []) c.code],
      'mil_on': milOn,
      'scanner_profile': connection.lastDetails?.profileName,
      'protocol': connection.session?.protocol.label,
      'app_version': AppConfig.appVersion,
    };
  }

  void _onFaults() {
    final at = faults.scannedAt;
    if (at == null || at == _lastSent || faults.scanning) return;
    if (!consent.allows(ConsentKind.diagnosticContributions)) return;
    final row = buildRow();
    if (row == null) return;
    _lastSent = at;
    unawaited(_send(row));
  }

  Future<void> _send(Map<String, Object?> row) async {
    try {
      await gateway.insertContribution(row);
      sent++;
    } catch (_) {
      _lastSent = null; // let a later notification retry
    }
  }

  void dispose() => faults.removeListener(_onFaults);
}
