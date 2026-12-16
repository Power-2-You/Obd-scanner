import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/settings/settings_repository.dart';
import '../core/telemetry/diagnostic_log.dart';
import '../core/telemetry/telemetry.dart';
import '../obd/commands/elm_channel.dart';
import '../obd/elm327_session.dart';
import '../transport/ble/ble_elm_transport.dart';
import '../transport/ble/ble_gateway.dart';
import '../transport/obd_transport.dart';
import '../transport/simulated/simulated_transport.dart';
import '../transport/simulated/simulated_vehicle.dart';
import '../transport/wifi/wifi_elm_transport.dart';
import 'bluetooth_status.dart';
import 'discovered_device.dart';

enum ConnectionPhase {
  idle,
  connecting,
  identifying,
  initialising,
  detectingVehicle,
  ready,

  /// Scanner verified, but the vehicle bus did not answer (ignition off).
  noVehicle,
  failed,
  disconnecting,
}

enum ProgressState { pending, running, done, failed, skipped }

class ConnectionStep {
  ConnectionStep(this.title);
  final String title;
  ProgressState state = ProgressState.pending;
  String? detail;
  DateTime? finishedAt;
}

/// The scanner a connection attempt was made to, kept so that "Try again"
/// after a failure goes back to the same one.
@immutable
sealed class ConnectTarget {
  const ConnectTarget();

  /// The scanner's name as the person picked it, e.g. "OBDII".
  String get name;
}

/// A Bluetooth scanner: one picked from a search, or the remembered one.
final class BleTarget extends ConnectTarget {
  const BleTarget({required this.id, required this.name});

  /// The device id (on iOS, a per-app UUID).
  final String id;
  @override
  final String name;

  @override
  bool operator ==(Object other) =>
      other is BleTarget && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// A Wi-Fi scanner at [host]:[port].
final class WifiTarget extends ConnectTarget {
  const WifiTarget({required this.host, required this.port});
  final String host;
  final int port;

  @override
  String get name => '$host:$port';

  @override
  bool operator ==(Object other) =>
      other is WifiTarget && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

/// The demo scanner with one simulated car.
final class DemoTarget extends ConnectTarget {
  const DemoTarget(this.scenario);
  final SimulationScenario scenario;

  @override
  String get name => scenario.title;

  @override
  bool operator ==(Object other) =>
      other is DemoTarget && other.scenario == scenario;

  @override
  int get hashCode => scenario.hashCode;
}

/// Orchestrates: connect transport → identify scanner (ATZ) → initialise
/// (ATE0 ATL0 ATS0 ATH1 ATSP0) → detect vehicle (0100, ATDPN, 0120/0140).
class ConnectionController extends ChangeNotifier {
  ConnectionController({
    required this.gateway,
    required this.settings,
    required this.log,
    required this.telemetry,
    this.overallTimeout = const Duration(seconds: 60),
  });

  final BleGateway gateway;
  final SettingsRepository settings;
  final DiagnosticLog log;
  final Telemetry telemetry;
  final Duration overallTimeout;

  ConnectionPhase phase = ConnectionPhase.idle;
  List<ConnectionStep> steps = [];
  ObdTransport? transport;
  Elm327Session? session;
  AppException? error;
  DateTime? connectedAt;
  SimulationScenario? scenario;

  /// The device that was last attempted (kept after failures for the
  /// developer screen – includes any discovered GATT table).
  TransportDetails? lastDetails;

  /// The scanner the last connection attempt went to – after a failure, the
  /// one that failed – whether or not it was ever remembered. Null before
  /// the first attempt. [retryLast] connects to it again.
  ConnectTarget? lastTarget;
  bool discoveredByScan = false;
  String? _banner;

  StreamSubscription<LinkState>? _linkSub;
  int _attempt = 0;
  bool _disposed = false;

  bool get isReady => phase == ConnectionPhase.ready;
  bool get isBusy => const {
    ConnectionPhase.connecting,
    ConnectionPhase.identifying,
    ConnectionPhase.initialising,
    ConnectionPhase.detectingVehicle,
    ConnectionPhase.disconnecting,
  }.contains(phase);
  bool get isLinked => transport?.state == LinkState.connected;
  bool get isSimulated => transport?.kind == TransportKind.simulated;
  TransportDetails? get details => transport?.details ?? lastDetails;
  ElmChannel? get channel => session?.channel;

  String get statusLabel => switch (phase) {
    ConnectionPhase.idle => 'Not connected',
    ConnectionPhase.connecting => 'Connecting…',
    ConnectionPhase.identifying => 'Identifying scanner…',
    ConnectionPhase.initialising => 'Preparing scanner…',
    ConnectionPhase.detectingVehicle => 'Talking to vehicle…',
    ConnectionPhase.ready => isSimulated ? 'Demo connected' : 'Connected',
    ConnectionPhase.noVehicle => 'Scanner ready · vehicle not responding',
    ConnectionPhase.failed => 'Connection failed',
    ConnectionPhase.disconnecting => 'Disconnecting…',
  };

  // ------------------------------------------------------------ entry points

  Future<void> connectSimulated(SimulationScenario s) {
    scenario = s;
    discoveredByScan = false;
    lastTarget = DemoTarget(s);
    return _connect(SimulatedTransport(scenario: s));
  }

  Future<void> connectBle(DiscoveredDevice device) => _connectBle(
    BleTarget(id: device.id, name: device.name),
    discovered: true,
  );

  // A saved device skips the scan screen, so it must still pass the
  // permission / Bluetooth-on checks that screen would have made.
  Future<void> connectSavedBle(SavedDevice saved) => _connectBle(
    BleTarget(id: saved.id, name: saved.name),
    checkBluetooth: true,
  );

  Future<void> connectWifi(String host, int port) {
    scenario = null;
    discoveredByScan = false;
    lastTarget = WifiTarget(host: host, port: port);
    return _connect(WifiElmTransport(host: host, port: port, log: log));
  }

  /// Connects to [lastTarget] again: after a failure, the scanner that
  /// failed – never a different, remembered one. Bluetooth is checked first,
  /// since it may have been switched off in between. Does nothing before
  /// the first attempt.
  Future<void> retryLast() => switch (lastTarget) {
    null => Future<void>.value(),
    final DemoTarget t => connectSimulated(t.scenario),
    final WifiTarget t => connectWifi(t.host, t.port),
    final BleTarget t => _connectBle(t, checkBluetooth: true),
  };

  Future<void> _connectBle(
    BleTarget target, {
    bool discovered = false,
    bool checkBluetooth = false,
  }) {
    scenario = null;
    discoveredByScan = discovered;
    lastTarget = target;
    return _connect(
      BleElmTransport(
        gateway: gateway,
        deviceId: target.id,
        deviceName: target.name,
        log: log,
      ),
      checkBluetooth: checkBluetooth,
    );
  }

  /// Read-only GATT capture of an unknown device for verification.
  Future<List<GattServiceInfo>> inspectDevice(DiscoveredDevice device) async {
    final t = BleElmTransport(
      gateway: gateway,
      deviceId: device.id,
      deviceName: device.name,
      log: log,
    );
    try {
      final services = await t.inspectOnly();
      lastDetails = t.details;
      return services;
    } finally {
      _notify();
    }
  }

  // --------------------------------------------------------------- pipeline

  Future<void> _connect(ObdTransport t, {bool checkBluetooth = false}) async {
    await disconnect(silent: true);
    final attempt = ++_attempt;
    error = null;
    transport = t;
    lastDetails = t.details;
    steps = [
      ConnectionStep('Connect to scanner'),
      ConnectionStep('Identify scanner'),
      ConnectionStep('Initialise diagnostic session'),
      ConnectionStep('Detect vehicle protocol'),
    ];
    telemetry.count('connect.attempt', {'kind': t.kind.name});
    log.info(LogCategory.connection, 'Connecting via ${t.kind.label}');

    // True (after cleaning up) when this attempt was cancelled or replaced.
    Future<bool> superseded() async {
      if (attempt == _attempt) return false;
      await _releaseSuperseded(t);
      return true;
    }

    try {
      await _pipeline(
        t,
        attempt,
        checkBluetooth: checkBluetooth,
      ).timeout(overallTimeout);
    } on TimeoutException {
      if (await superseded()) return;
      await _fail(
        const TransportException(
          TransportFailure.timeout,
          'Connecting took too long. Make sure the IQ is switched on, plugged '
          'in and close to your phone, then try again.',
        ),
      );
    } on AppException catch (e) {
      if (await superseded()) return;
      if (e is ObdException &&
          (e.failure == ObdFailure.unableToConnect ||
              e.failure == ObdFailure.noData) &&
          (session?.isInitialised ?? false)) {
        _markRunning(ProgressState.failed, e.userMessage);
        error = e;
        phase = ConnectionPhase.noVehicle;
        telemetry.count('connect.no_vehicle');
        _notify();
        return;
      }
      await _fail(e);
    } catch (e, st) {
      if (await superseded()) return;
      telemetry.recordError(e, st, context: 'connect');
      await _fail(
        TransportException(
          TransportFailure.connectFailed,
          'Something went wrong while connecting.',
          detail: '$e',
        ),
      );
    }
  }

  Future<void> _pipeline(
    ObdTransport t,
    int attempt, {
    bool checkBluetooth = false,
  }) async {
    _setPhase(ConnectionPhase.connecting, 0);
    if (checkBluetooth) await _ensureBluetoothReady();
    await t.open();
    lastDetails = t.details;
    if (attempt != _attempt) {
      // Cancelled or replaced while the link was coming up: do not leave it
      // connected behind the app's back.
      await _releaseSuperseded(t);
      return;
    }
    _linkSub = t.stateChanges.listen(_onLinkState);
    _complete(0, t.details.profileName ?? t.kind.label);

    final s = Elm327Session(
      channel: ElmChannel(transport: t, log: log),
      log: log,
    );
    session = s;

    _setPhase(ConnectionPhase.identifying, 1);
    final id = await s.identify();
    if (attempt != _attempt) return;
    _banner = id.banner;
    _complete(1, id.banner);

    _setPhase(ConnectionPhase.initialising, 2);
    await s.initialise();
    if (attempt != _attempt) return;
    _complete(
      2,
      s.warnings.isEmpty
          ? 'ATE0 ATL0 ATS0 ATH1 ATSP0'
          : '${s.warnings.length} warning(s)',
    );

    // Remember only real scanners that proved they are ELM327-compatible.
    // Best effort: failing to save the shortcut must not tear down a link
    // that has just been verified.
    if (t.kind != TransportKind.simulated) {
      try {
        await settings.rememberDevice(
          SavedDevice(
            kind: t.kind,
            id: t.details.deviceId,
            name: t.details.deviceName,
          ),
        );
      } catch (e) {
        log.warn(LogCategory.connection, 'Could not remember the scanner: $e');
      }
    }

    await _detectVehicle(attempt);
  }

  Future<void> _ensureBluetoothReady() async {
    if (!kIsWeb) {
      try {
        await gateway.requestPermissions();
      } catch (e) {
        throw TransportException(
          TransportFailure.permissionDenied,
          bluetoothPermissionMessage,
          detail: '$e',
        );
      }
    }
    BleAvailability availability;
    try {
      availability = await gateway.availability();
    } catch (_) {
      availability = BleAvailability.unsupported;
    }
    final blocked = bluetoothBlockedMessage(availability);
    if (blocked == null) return;
    throw TransportException(switch (availability) {
      BleAvailability.poweredOff => TransportFailure.bluetoothOff,
      BleAvailability.unauthorized => TransportFailure.permissionDenied,
      BleAvailability.unsupported => TransportFailure.bluetoothUnavailable,
      _ => TransportFailure.connectFailed,
    }, blocked);
  }

  Future<void> _detectVehicle(int attempt) async {
    final s = session!;
    _setPhase(ConnectionPhase.detectingVehicle, 3);
    final supported = await s.discoverSupportedPids();
    if (attempt != _attempt) return;
    _complete(
      3,
      '${s.protocol.label} · ${supported.pids.length} values supported',
    );
    phase = ConnectionPhase.ready;
    connectedAt = DateTime.now();
    telemetry.count('connect.success', {
      ..._scannerProps(transport!),
      'protocol': s.protocol.label,
      'pids': supported.pids.length,
      'scanned': discoveredByScan,
    });
    log.info(LogCategory.connection, 'Ready');
    _notify();
  }

  /// After "ignition off": try the vehicle again on the same scanner link.
  Future<void> retryVehicleDetection() async {
    if (session == null || !isLinked) return;
    error = null;
    steps[3]
      ..state = ProgressState.pending
      ..detail = null;
    final attempt = _attempt;
    try {
      await _detectVehicle(attempt);
    } on ObdException catch (e) {
      _markRunning(ProgressState.failed, e.userMessage);
      error = e;
      phase = ConnectionPhase.noVehicle;
      _notify();
    } on AppException catch (e) {
      await _fail(e);
    }
  }

  void _onLinkState(LinkState s) {
    if (s != LinkState.disconnected) return;
    if (phase == ConnectionPhase.disconnecting ||
        phase == ConnectionPhase.idle) {
      return;
    }
    log.warn(LogCategory.connection, 'Scanner link dropped');
    telemetry.count('connect.dropped');
    error = const TransportException(
      TransportFailure.disconnected,
      'The scanner disconnected. Check the IQ is still powered and in range.',
    );
    phase = ConnectionPhase.failed;
    // Release everything the dead link held, or each reconnect would leave a
    // listening channel and open stream controllers behind.
    final dead = session;
    _cleanupSession();
    unawaited(_releaseLink(transport, dead));
    _notify();
  }

  /// Cleans up an attempt that was cancelled or replaced while connecting.
  /// If a newer attempt is already using the same device the radio is left
  /// alone: closing the old transport would drop the newer attempt's link.
  Future<void> _releaseSuperseded(ObdTransport t) async {
    final current = transport;
    final sameDeviceInUse =
        current != null &&
        !identical(current, t) &&
        current.details.deviceId == t.details.deviceId;
    if (!sameDeviceInUse) {
      try {
        await t.close();
      } catch (_) {}
    }
    await _disposeTransport(t);
  }

  /// Stops listening to a finished link and closes its channel and transport.
  Future<void> _releaseLink(ObdTransport? t, Elm327Session? s) async {
    final sub = _linkSub;
    _linkSub = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await s?.close();
    } catch (_) {}
    try {
      await t?.close();
    } catch (_) {}
    await _disposeTransport(t);
  }

  Future<void> _disposeTransport(ObdTransport? t) async {
    if (t is BaseTransport) {
      try {
        await t.dispose();
      } catch (_) {}
    }
  }

  Future<void> disconnect({bool silent = false}) async {
    _attempt++;
    final t = transport;
    if (t == null) {
      if (!silent) {
        phase = ConnectionPhase.idle;
        _notify();
      }
      return;
    }
    phase = ConnectionPhase.disconnecting;
    if (!silent) _notify();
    await _linkSub?.cancel();
    _linkSub = null;
    try {
      await session?.close();
      await t.close();
    } catch (_) {}
    await _disposeTransport(t);
    _cleanupSession();
    transport = null;
    phase = ConnectionPhase.idle;
    connectedAt = null;
    _notify();
  }

  Future<void> forgetSavedDevice() => settings.rememberDevice(null);

  // ----------------------------------------------------------------- helpers

  /// Scanner facts worth knowing for hardware-compatibility analytics. Only
  /// the matched profile and the ELM banner – never the device name (users
  /// can rename scanners) or its id.
  Map<String, Object> _scannerProps(ObdTransport t) => {
    'kind': t.kind.name,
    'profile': t.details.profileName ?? 'unmatched',
    'banner': ?_banner,
  };

  Future<void> _fail(AppException e) async {
    error = e;
    _markRunning(ProgressState.failed, e.userMessage);
    final t0 = transport;
    telemetry.count('connect.failed', {
      if (t0 != null) ..._scannerProps(t0) else 'kind': 'unknown',
      'reason': switch (e) {
        TransportException(:final failure) => failure.name,
        ObdException(:final failure) => failure.name,
        _ => e.runtimeType.toString(),
      },
    });
    log.error(
      LogCategory.connection,
      '${e.userMessage}${e.detail == null ? '' : ' – ${e.detail}'}',
    );
    await _linkSub?.cancel();
    _linkSub = null;
    final t = transport;
    if (t != null) lastDetails = t.details;
    try {
      await session?.close();
      // Close even a transport that already reports "disconnected": a BLE
      // connect that timed out can still be pending inside the OS.
      if (t != null) await t.close();
    } catch (_) {}
    await _disposeTransport(t);
    _cleanupSession();
    transport = null;
    phase = ConnectionPhase.failed;
    _notify();
  }

  void _cleanupSession() {
    session = null;
  }

  void _setPhase(ConnectionPhase p, int stepIndex) {
    phase = p;
    steps[stepIndex].state = ProgressState.running;
    _notify();
  }

  void _complete(int i, String detail) {
    steps[i]
      ..state = ProgressState.done
      ..detail = detail
      ..finishedAt = DateTime.now();
    _notify();
  }

  void _markRunning(ProgressState s, String detail) {
    for (final step in steps) {
      if (step.state == ProgressState.running) {
        step
          ..state = s
          ..detail = detail
          ..finishedAt = DateTime.now();
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _linkSub?.cancel();
    unawaited(session?.close());
    transport?.close();
    super.dispose();
  }
}
