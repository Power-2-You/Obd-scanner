import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/telemetry/diagnostic_log.dart';
import '../core/telemetry/redactor.dart';
import '../transport/ble/ble_gateway.dart';
import 'bluetooth_status.dart';
import 'discovered_device.dart';

/// Scans for nearby BLE devices and classifies them. Scanning is passive –
/// it only listens to advertisements and never connects or writes.
class DeviceDiscovery extends ChangeNotifier {
  DeviceDiscovery({required this.gateway, required this.log}) {
    // iOS reports the radio's state when it is ready (after the permission
    // prompt, or when Bluetooth is switched on in Control Centre). Follow it,
    // so an error shown earlier does not stay on screen once it is fixed.
    _stateSub = gateway.availabilityChanges.listen(
      _onAvailability,
      onError: (Object e) =>
          log.warn(LogCategory.connection, 'Bluetooth state error: $e'),
    );
  }

  final BleGateway gateway;
  final DiagnosticLog log;

  BleAvailability availability = BleAvailability.unknown;
  bool scanning = false;
  String? error;

  /// True when the only way forward is the system Settings app (Bluetooth
  /// access was denied). The connect screen can offer an "Open Settings"
  /// button; the [error] copy already tells the user where to go.
  bool get needsSettings => availability == BleAvailability.unauthorized;
  final Map<String, DiscoveredDevice> _devices = {};
  StreamSubscription<BleScanHit>? _sub;
  StreamSubscription<BleAvailability>? _stateSub;
  Timer? _timer;
  bool _starting = false;
  bool _disposed = false;

  List<DiscoveredDevice> get devices {
    final list = _devices.values.toList();
    list.sort((a, b) {
      final c = a.compatibility.index.compareTo(b.compatibility.index);
      if (c != 0) return c;
      return (b.rssi ?? -200).compareTo(a.rssi ?? -200);
    });
    return list;
  }

  List<DiscoveredDevice> get candidates => devices
      .where((d) => d.compatibility != DeviceCompatibility.unknown)
      .toList();

  List<DiscoveredDevice> get others => devices
      .where((d) => d.compatibility == DeviceCompatibility.unknown)
      .toList();

  DiscoveredDevice? byId(String id) => _devices[id];

  Future<BleAvailability> refreshAvailability() async {
    try {
      availability = await gateway.availability();
    } catch (e) {
      // A failed or timed-out query (iOS sends no state while its permission
      // prompt is open) says nothing about the hardware: never call it
      // "unsupported", which would hide the search for good.
      log.warn(LogCategory.connection, 'Bluetooth state unavailable: $e');
      availability = BleAvailability.unknown;
    }
    _notify();
    return availability;
  }

  void _onAvailability(BleAvailability a) {
    if (_disposed) return;
    // After a denial the way out is Settings: only a definite answer from the
    // radio (on or off) replaces that message; an in-between state does not.
    if (error == bluetoothPermissionMessage &&
        a != BleAvailability.poweredOn &&
        a != BleAvailability.poweredOff) {
      return;
    }
    final wasBlocked =
        error != null &&
        (error == bluetoothPermissionMessage ||
            error == bluetoothBlockedMessage(availability));
    availability = a;
    if (wasBlocked) error = bluetoothBlockedMessage(a);
    _notify();
  }

  Future<void> start({Duration duration = const Duration(seconds: 12)}) async {
    // `scanning` is only set after the awaits below, so a second tap in that
    // window must be turned away here or it would leak a second subscription.
    if (scanning || _starting) return;
    _starting = true;
    try {
      await _start(duration);
    } finally {
      _starting = false;
    }
  }

  Future<void> _start(Duration duration) async {
    error = null;
    try {
      // Browsers have no permission step: the picker itself asks, and it must
      // be opened straight from the tap.
      if (!kIsWeb) await gateway.requestPermissions();
    } catch (e) {
      error = bluetoothPermissionMessage;
      log.warn(LogCategory.connection, 'Bluetooth permission denied: $e');
      availability = BleAvailability.unauthorized;
      _notify();
      return;
    }
    await refreshAvailability();
    final blocked = bluetoothBlockedMessage(availability);
    if (blocked != null) {
      error = blocked;
      _notify();
      return;
    }

    _devices.removeWhere(
      (_, d) =>
          DateTime.now().difference(d.lastSeen) > const Duration(minutes: 2),
    );
    scanning = true;
    _notify();
    log.info(LogCategory.connection, 'BLE scan started');
    await _sub?.cancel();
    _sub = gateway.scanResults.listen(_onHit);
    try {
      await gateway.startScan();
    } catch (e) {
      log.warn(LogCategory.connection, 'BLE scan failed to start: $e');
      error =
          'Could not start searching. Turn Bluetooth off and on in '
          'Control Centre, then try again.';
      await stop();
      return;
    }
    _timer = Timer(duration, stop);
  }

  void _onHit(BleScanHit hit) {
    final isNew = !_devices.containsKey(hit.deviceId);
    var d = DiscoveredDevice.fromScan(hit);
    // A browser only reveals the one device the user picked in its own
    // chooser, with no service list – so treat it as a candidate scanner.
    if (kIsWeb && d.compatibility == DeviceCompatibility.unknown) {
      d = d.asCandidate();
    }
    _devices[hit.deviceId] = d;
    if (isNew) {
      log.debug(
        LogCategory.connection,
        'Found ${d.name} [${Redactor.deviceId(d.id)}] ${d.rssi ?? '?'} dBm – '
        '${d.compatibility.label}',
      );
    }
    _notify();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    if (!scanning) return;
    scanning = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await gateway.stopScan();
    } catch (_) {}
    log.info(
      LogCategory.connection,
      'BLE scan stopped (${_devices.length} devices)',
    );
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _sub?.cancel();
    _stateSub?.cancel();
    super.dispose();
  }
}
