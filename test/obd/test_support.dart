import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';

/// Transport driven by a script: each command maps to a queue of replies,
/// consumed in order (the last one repeats). A null reply means the scanner
/// stays silent, which the channel sees as a timeout. [dropLink] as a reply
/// makes the link drop instead (an immediate, fast failure).
class ScriptedElm extends BaseTransport {
  ScriptedElm(Map<String, List<String?>> script, {this.elm = true})
    : _script = {
        for (final e in script.entries) e.key: [...e.value],
      };

  /// Reply marker: the link drops when this command is written.
  static const dropLink = '<link dropped>';

  final Map<String, List<String?>> _script;
  final bool elm;
  final List<String> written = [];

  @override
  TransportKind get kind => TransportKind.bleElm327;
  @override
  TransportDetails get details => const TransportDetails(
    kind: TransportKind.bleElm327,
    deviceId: 'x',
    deviceName: 'scripted',
  );
  @override
  bool get carriesElmSerial => elm && state == LinkState.connected;
  @override
  Future<void> open({Duration timeout = Duration.zero}) async =>
      setState(LinkState.connected);
  @override
  Future<void> close() async => setState(LinkState.disconnected);

  void inject(String text) => emit(Uint8List.fromList(latin1.encode(text)));

  @override
  Future<void> write(Uint8List data) async {
    final cmd = latin1.decode(data).trim();
    written.add(cmd);
    final queue = _script[cmd];
    if (queue == null || queue.isEmpty) return;
    final reply = queue.length > 1 ? queue.removeAt(0) : queue.first;
    if (reply == dropLink) {
      scheduleMicrotask(() => setState(LinkState.disconnected));
    } else if (reply != null) {
      scheduleMicrotask(() => inject(reply));
    }
  }
}

/// A single-frame reply from the engine module (CAN 11-bit, headers on,
/// spaces off, padded to 8 bytes), e.g. `canReply([0x41, 0x0D, 0x32])`.
String canReply(List<int> data, {int header = 0x7E8}) {
  final frame = [data.length, ...data];
  while (frame.length < 8) {
    frame.add(0);
  }
  final hex = frame
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join();
  return '${header.toRadixString(16).toUpperCase()}$hex\r\r>';
}

/// Replies for the handshake plus a CAN vehicle that supports a few PIDs.
Map<String, List<String?>> handshake() => {
  'ATZ': ['ELM327 v1.5\r\r>'],
  'ATE0': ['OK\r\r>'],
  'ATL0': ['OK\r\r>'],
  'ATS0': ['OK\r\r>'],
  'ATH1': ['OK\r\r>'],
  'ATSP0': ['OK\r\r>'],
};

/// A session on [t] that is identified and initialised, with short timeouts
/// so silence is detected quickly in tests.
Future<Elm327Session> readySession(
  ScriptedElm t, {
  Duration timeout = const Duration(milliseconds: 40),
  Duration resync = const Duration(milliseconds: 20),
}) async {
  await t.open();
  final log = DiagnosticLog();
  final s = Elm327Session(
    channel: ElmChannel(
      transport: t,
      log: log,
      defaultTimeout: timeout,
      resyncWindow: resync,
    ),
    log: log,
  );
  await s.identify();
  await s.initialise();
  return s;
}

class NullGateway implements BleGateway {
  @override
  Future<BleAvailability> availability() async => BleAvailability.poweredOn;
  @override
  Stream<BleAvailability> get availabilityChanges => const Stream.empty();
  @override
  Future<void> requestPermissions() async {}
  @override
  Stream<BleScanHit> get scanResults => const Stream.empty();
  @override
  Future<void> startScan({List<String> withServices = const []}) async {}
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(
    String deviceId, {
    Duration timeout = Duration.zero,
  }) async {}
  @override
  Future<void> disconnect(String deviceId) async {}
  @override
  Stream<bool> connectionChanges(String deviceId) => const Stream.empty();
  @override
  Future<List<GattServiceInfo>> discoverServices(String deviceId) async =>
      const [];
  @override
  Future<void> subscribe(
    String d,
    String s,
    String c, {
    bool indicate = false,
  }) async {}
  @override
  Stream<Uint8List> values(String d, String c) => const Stream.empty();
  @override
  Future<void> write(
    String d,
    String s,
    String c,
    Uint8List v, {
    bool withoutResponse = false,
  }) async {}
}

/// A connection controller that is "ready" on [session], without going
/// through a real connect.
ConnectionController readyConnection(Elm327Session session) {
  final log = DiagnosticLog();
  final c = ConnectionController(
    gateway: NullGateway(),
    settings: SettingsRepository(MemoryDocumentStore()),
    log: log,
    telemetry: Telemetry(log: log),
  );
  c.session = session;
  c.phase = ConnectionPhase.ready;
  return c;
}
