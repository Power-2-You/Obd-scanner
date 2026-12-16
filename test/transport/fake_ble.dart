import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_profiles.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_elm327.dart';

/// Fake radio. A peripheral is a GATT table plus, optionally, an ELM327
/// emulator wired behind the documented write/notify characteristics.
class FakeBleGateway implements BleGateway {
  FakeBleGateway({required this.services, this.elm});

  final List<GattServiceInfo> services;
  final SimulatedElm327? elm;
  final List<(String, String, String)> writes = [];
  final List<String> subscriptions = [];
  final _values = StreamController<(String, Uint8List)>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final StringBuffer _line = StringBuffer();
  String? _notifyChar;
  bool connected = false;

  // --- Knobs and counters for tests --------------------------------------
  int connectCalls = 0;
  int disconnectCalls = 0;
  int permissionRequests = 0;

  /// When set, [connect] throws this instead of connecting.
  Object? connectError;

  /// When set, [connect] waits for this before returning (a pending connect).
  Completer<void>? connectGate;

  /// When set, [requestPermissions] throws it (permission denied).
  Object? permissionError;
  BleAvailability availabilityValue = BleAvailability.poweredOn;

  @override
  Future<void> connect(
    String deviceId, {
    Duration timeout = Duration.zero,
  }) async {
    connectCalls++;
    final gate = connectGate;
    if (gate != null) await gate.future;
    final err = connectError;
    if (err != null) throw err;
    connected = true;
    _conn.add(true);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    disconnectCalls++;
    connected = false;
    _conn.add(false);
  }

  @override
  Stream<bool> connectionChanges(String deviceId) => _conn.stream;

  @override
  Future<List<GattServiceInfo>> discoverServices(String deviceId) async =>
      services;

  @override
  Future<void> subscribe(
    String deviceId,
    String service,
    String characteristic, {
    bool indicate = false,
  }) async {
    subscriptions.add(characteristic);
    _notifyChar = characteristic;
  }

  @override
  Stream<Uint8List> values(String deviceId, String characteristic) =>
      _values.stream.where((e) => e.$1 == characteristic).map((e) => e.$2);

  @override
  Future<void> write(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value, {
    bool withoutResponse = false,
  }) async {
    writes.add((service, characteristic, latin1.decode(value)));
    final e = elm;
    if (e == null) return;
    for (final ch in latin1.decode(value).split('')) {
      if (ch != '\r') {
        _line.write(ch);
        continue;
      }
      final out = latin1.encode(e.process(_line.toString()));
      _line.clear();
      scheduleMicrotask(() {
        for (var i = 0; i < out.length; i += 20) {
          _values.add((
            _notifyChar!,
            Uint8List.fromList(out.sublist(i, (i + 20).clamp(0, out.length))),
          ));
        }
      });
    }
  }

  // Unused by the transport.
  @override
  Future<BleAvailability> availability() async => availabilityValue;
  @override
  Stream<BleAvailability> get availabilityChanges => const Stream.empty();
  @override
  Future<void> requestPermissions() async {
    permissionRequests++;
    final err = permissionError;
    if (err != null) throw err;
  }

  @override
  Stream<BleScanHit> get scanResults => const Stream.empty();
  @override
  Future<void> startScan({List<String> withServices = const []}) async {}
  @override
  Future<void> stopScan() async {}
}

GattServiceInfo svc(String uuid, Map<String, List<String>> chars) =>
    GattServiceInfo(
      uuid: bleUuid(uuid),
      characteristics: [
        for (final e in chars.entries)
          GattCharacteristicInfo(uuid: bleUuid(e.key), properties: e.value),
      ],
    );

/// The documented FFF0 serial profile, as most ELM327 clones expose it.
List<GattServiceInfo> elmProfileServices() => [
  svc('1800', {
    '2A00': ['read'],
  }),
  svc('FFF0', {
    'FFF1': ['read', 'notify'],
    'FFF2': ['write', 'writeWithoutResponse'],
  }),
];
