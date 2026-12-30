import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/telemetry/diagnostic_log.dart';
import '../dtc/dtc.dart';
import '../dtc/freeze_frame.dart';
import 'commands/elm_channel.dart';
import 'obd_protocol.dart';
import 'parsing/elm_reply.dart';
import 'parsing/frame_parser.dart';
import 'pids.dart';

/// What the scanner said about itself in reply to ATZ.
@immutable
class ScannerIdentity {
  const ScannerIdentity({
    required this.banner,
    required this.family,
    this.version,
    this.verifiedByBehaviour = false,
  });

  /// Raw identification text, e.g. "ELM327 v1.5".
  final String banner;

  /// ELM327, STN (OBDLink) or unrecognised.
  final String family;
  final String? version;

  /// True when the banner was not a known brand but the device answered ATI
  /// and acknowledged ATE0 exactly as the ELM327 command set specifies.
  final bool verifiedByBehaviour;

  bool get recognised => family != 'unrecognised';

  static final RegExp _elm = RegExp(
    r'ELM ?327\s*v?([0-9.]+[a-z]?)?',
    caseSensitive: false,
  );
  static final RegExp _stn = RegExp(
    r'(STN\d{4})\s*v?([0-9.]+)?',
    caseSensitive: false,
  );

  static ScannerIdentity fromBanner(String banner) {
    final b = banner.trim();
    final stn = _stn.firstMatch(b);
    if (stn != null) {
      return ScannerIdentity(
        banner: b,
        family: stn.group(1)!.toUpperCase(),
        version: stn.group(2),
      );
    }
    if (b.toUpperCase().contains('OBDLINK')) {
      return ScannerIdentity(banner: b, family: 'OBDLink (STN)');
    }
    final elm = _elm.firstMatch(b);
    if (elm != null) {
      return ScannerIdentity(
        banner: b,
        family: 'ELM327',
        version: elm.group(1),
      );
    }
    return ScannerIdentity(banner: b, family: 'unrecognised');
  }
}

enum ReadingStatus { live, unsupported, noData, error }

@immutable
class PidReading {
  const PidReading({
    required this.pid,
    required this.status,
    required this.time,
    this.value,
    this.ecu,
    this.raw,
    this.message,
    this.isStale = false,
    this.text,
  });

  final int pid;
  final ReadingStatus status;

  /// When the scanner produced this reading.
  final DateTime time;

  /// Decoded value. For enumerated parameters ([PidDefinition.isText]) this
  /// is the raw code; [text] says what it means.
  final double? value;
  final String? ecu;
  final String? raw;
  final String? message;

  /// Plain-English meaning of an enumerated parameter, e.g. "Closed loop
  /// (using oxygen sensor)". Null for measurements.
  final String? text;

  /// True once a later attempt to refresh this reading failed (timeout,
  /// dropped link). The number is the last one the vehicle gave and is no
  /// longer known to be current, so it is never reported as a value.
  final bool isStale;

  bool get hasValue =>
      status == ReadingStatus.live && value != null && !isStale;

  /// Time since the scanner produced this reading.
  Duration age([DateTime? now]) => (now ?? DateTime.now()).difference(time);

  /// Same reading, flagged as no longer current.
  PidReading asStale() => PidReading(
    pid: pid,
    status: status,
    time: time,
    value: value,
    ecu: ecu,
    raw: raw,
    message: message,
    isStale: true,
    text: text,
  );
}

@immutable
class DtcReadResult {
  const DtcReadResult({
    required this.status,
    required this.codes,
    required this.respondingModules,
    this.problems = const [],
    this.rawStatus,
  });

  final DtcStatus status;
  final List<DiagnosticTroubleCode> codes;

  /// Modules that answered the request (even with zero codes).
  final List<String> respondingModules;
  final List<String> problems;
  final ElmStatus? rawStatus;

  /// True when at least one module returned a valid answer. Only then does an
  /// empty [codes] list mean "no codes"; otherwise it means "unknown".
  bool get answered => respondingModules.isNotEmpty;
}

/// What the vehicle said to a request to clear its codes. A refusal is
/// thrown instead; see [Elm327Session.clearDtcs].
enum ClearDtcsReply {
  /// At least one module confirmed (positive response 44).
  accepted,

  /// No usable answer. The codes may or may not have been cleared, so read
  /// them again before saying either.
  unconfirmed,
}

/// Drives an ELM327-compatible interpreter through identification,
/// initialisation and OBD-II requests.
///
/// Guarantees:
///  * Nothing except `ATZ` (and, for unbranded banners, `ATI` / `ATE0`) is
///    sent until the device identifies itself as, or behaves as, an
///    ELM327-compatible interpreter.
///  * No OBD request is sent until initialisation has completed.
///  * Every service used is read-only (see CommandPolicy) except
///    [clearDtcs], which runs only when it is called.
class Elm327Session {
  Elm327Session({required this.channel, required this.log});

  final ElmChannel channel;
  final DiagnosticLog log;

  ScannerIdentity? identity;
  ObdProtocol protocol = ObdProtocol.unknown;
  SupportedPids supported = SupportedPids.none;
  final Map<String, Set<int>> supportedByModule = {};
  final List<String> warnings = [];
  bool _initialised = false;

  bool get isIdentified => identity?.recognised ?? false;
  bool get isInitialised => _initialised;

  // ------------------------------------------------------------ handshake --

  Future<ScannerIdentity> identify() async {
    final reply = await channel.send(
      'ATZ',
      timeout: const Duration(seconds: 6),
      retries: 1,
    );
    final banner = reply.lines.join(' ');
    var id = ScannerIdentity.fromBanner(banner);
    if (!id.recognised) id = await _identifyByBehaviour(banner);
    identity = id;
    if (!id.recognised) {
      log.error(
        LogCategory.connection,
        'Device did not identify as ELM327/STN: "$banner"',
      );
      throw ObdException(
        ObdFailure.notElmCompatible,
        'This device did not identify itself as an OBD-II scanner, so no '
        'diagnostic commands were sent.',
        detail: banner.isEmpty ? reply.status.name : banner,
      );
    }
    log.info(
      LogCategory.connection,
      'Scanner identified: ${id.family} ${id.version ?? ''}'.trim(),
    );
    return id;
  }

  /// The supplier document for the scanner's OBD module ("OBD 产品通信协议") lists
  /// the ELM327 AT command set but not the module's version string, and
  /// unbranded modules often print something other than "ELM327". When the
  /// ATZ banner is not a known brand, confirm ELM327 behaviour instead:
  /// `ATI` must return an identification (not `?`) and `ATE0` must be
  /// acknowledged with `OK`. Both commands are read-only and in the
  /// supplier's documented command list.
  Future<ScannerIdentity> _identifyByBehaviour(String atzBanner) async {
    final unrecognised = ScannerIdentity(
      banner: atzBanner,
      family: 'unrecognised',
    );
    try {
      final ati = await channel.send(
        'ATI',
        timeout: const Duration(seconds: 2),
      );
      final atiText = ati.lines.join(' ').trim();
      final byAti = ScannerIdentity.fromBanner(atiText);
      if (byAti.recognised) return byAti;
      if (!ati.isOk || atiText.isEmpty) return unrecognised;

      final echoOff = await channel.send(
        'ATE0',
        timeout: const Duration(seconds: 2),
      );
      if (!echoOff.hasOkToken) return unrecognised;

      warnings.add(
        'Scanner identifies as "$atiText" (not a known brand); accepted '
        'because it follows the ELM327 AT command set (ATI answered, ATE0 OK).',
      );
      log.warn(
        LogCategory.connection,
        'Unbranded ELM327-compatible interpreter accepted by behaviour: '
        '"$atiText"',
      );
      return ScannerIdentity(
        banner: atiText,
        family: 'ELM327-compatible',
        verifiedByBehaviour: true,
      );
    } on ObdException {
      return unrecognised;
    }
  }

  Future<void> initialise() async {
    if (!isIdentified) {
      throw const ObdException(
        ObdFailure.notReady,
        'Scanner must be identified before initialisation.',
      );
    }
    // Required settings – failure means the device is not usable.
    await _expectOk('ATE0', required: true);
    // Optional – the parser copes without them, so only warn.
    await _expectOk('ATL0');
    await _expectOk('ATS0');
    await _expectOk('ATH1');
    await _expectOk('ATSP0', required: true);
    _initialised = true;
    log.info(LogCategory.connection, 'Diagnostic session initialised');
  }

  Future<void> _expectOk(String cmd, {bool required = false}) async {
    final r = await channel.send(cmd, retries: 1);
    if (r.hasOkToken) return;
    final msg = '$cmd not acknowledged (${r.status.name}: ${r.raw.trim()})';
    if (required) {
      throw ObdException(
        ObdFailure.adapterError,
        'The scanner rejected a setup command.',
        detail: msg,
      );
    }
    warnings.add(msg);
    log.warn(LogCategory.connection, msg);
  }

  // -------------------------------------------------------- capabilities --

  /// Queries supported PIDs (0100, then each further bitmap 0120 … 01A0 for
  /// as long as the previous one advertises it) and the detected bus
  /// protocol. The first request triggers the adapter's automatic protocol
  /// search, which can take several seconds.
  ///
  /// A range whose bitmap could not be read (no answer, NO DATA or an
  /// unreadable reply) stays unknown (not "unsupported"), and so do the
  /// ones after it; the vehicle already answered 0100, so that never fails
  /// the connection. Once a bitmap says nothing follows, every later range
  /// is known to be unsupported without asking.
  Future<SupportedPids> discoverSupportedPids() async {
    _requireReady();
    final first = await channel.send(
      '0100',
      timeout: const Duration(seconds: 20),
      retries: 1,
      accept: _answers(0x41, pid: 0x00),
    );
    _throwIfVehicleUnreachable(first);

    final dpn = await channel.send('ATDPN');
    if (dpn.isOk && dpn.lines.isNotEmpty) {
      protocol = ObdProtocol.fromDpn(dpn.lines.first);
    }
    log.info(LogCategory.connection, 'Vehicle protocol: ${protocol.label}');

    // A reply with data but no `41 00` frame tells us nothing about the
    // vehicle; do not turn it into "no PIDs are supported".
    final initial = _mergeBitmap(SupportedPids.none, 0x00, first);
    if (initial == null) {
      log.warn(LogCategory.parser, 'No valid 41 00 frame in the 0100 reply');
      throw ObdException(
        ObdFailure.malformedResponse,
        'The vehicle\'s reply could not be understood. Try again.',
        detail: first.raw.trim(),
      );
    }
    var result = initial;
    final ranges = SupportedPids.rangeBases.skip(1).toList();
    for (final base in ranges) {
      if (!result.supports(base)) {
        // The vehicle reports no PIDs beyond this point: mark the remaining
        // ranges as known-unsupported instead of probing them.
        for (final rest in ranges.where((r) => r >= base)) {
          result = result.merge(rest, const {});
        }
        break;
      }
      final cmd = '01${base.toRadixString(16).padLeft(2, '0').toUpperCase()}';
      final ElmReply r;
      try {
        r = await channel.send(
          cmd,
          timeout: const Duration(seconds: 4),
          retries: 1,
          accept: _answers(0x41, pid: base),
        );
      } on ObdException catch (e) {
        // Only silence is shrugged off here. A dropped link
        // (TransportException) or a closed session still ends the attempt.
        if (e.failure != ObdFailure.timeout) rethrow;
        log.warn(
          LogCategory.connection,
          'Supported-PID range $cmd: '
          '${e.userMessage} It stays unknown.',
        );
        break;
      }
      if (!r.isOk) break;
      final merged = _mergeBitmap(result, base, r);
      if (merged == null) {
        // Unreadable: leave this range unknown instead of "unsupported".
        log.warn(
          LogCategory.parser,
          'No valid 41 ${base.toRadixString(16).toUpperCase()} frame in '
          'the reply',
        );
        break;
      }
      result = merged;
    }
    supported = result;
    log.info(
      LogCategory.decode,
      'Supported PIDs: ${result.pids.map((p) => p.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ')}',
    );
    return result;
  }

  /// Folds a `41 <base>` bitmap reply into [current]. Null when the reply
  /// contains no such frame.
  SupportedPids? _mergeBitmap(SupportedPids current, int base, ElmReply reply) {
    final parsed = _parse(reply);
    var merged = current.merge(base, {});
    var found = false;
    for (final m in parsed.messages) {
      if (m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == base) {
        final pids = SupportedPids.decodeBitmap(base, m.data.sublist(2, 6));
        supportedByModule.putIfAbsent(m.ecuLabel, () => {}).addAll(pids);
        merged = merged.merge(base, pids);
        found = true;
      }
    }
    return found ? merged : null;
  }

  void _throwIfVehicleUnreachable(ElmReply r) {
    switch (r.status) {
      case ElmStatus.ok:
        return;
      case ElmStatus.unableToConnect:
      case ElmStatus.busInitError:
        throw ObdException(
          ObdFailure.unableToConnect,
          'The scanner could not talk to the vehicle. Turn the ignition on '
          '(or start the engine) and check the OBD plug is fully seated.',
          detail: r.status.description,
        );
      case ElmStatus.noData:
        throw ObdException(
          ObdFailure.noData,
          'The vehicle did not answer. Turn the ignition on and try again.',
          detail: r.status.description,
        );
      default:
        throw ObdException(
          ObdFailure.busError,
          'Communication problem with the vehicle.',
          detail: r.status.description,
        );
    }
  }

  // --------------------------------------------------------------- reads --

  Future<PidReading> readPid(int pid) async {
    _requireReady();
    final def = Pids.all[pid];
    final now = DateTime.now();
    if (def == null && pid != Pids.monitorStatus) {
      return PidReading(
        pid: pid,
        status: ReadingStatus.unsupported,
        time: now,
        message: 'Not decoded by this app',
      );
    }
    if (supported.knows(pid) && !supported.supports(pid)) {
      return PidReading(
        pid: pid,
        status: ReadingStatus.unsupported,
        time: now,
        message: 'Vehicle does not report this value',
      );
    }
    final cmd = '01${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    final reply = await channel.send(
      cmd,
      retries: 1,
      accept: _answers(0x41, pid: pid),
    );
    if (reply.status == ElmStatus.noData) {
      return PidReading(
        pid: pid,
        status: ReadingStatus.noData,
        time: now,
        raw: reply.raw,
        message: 'No module answered',
      );
    }
    if (!reply.isOk) {
      return PidReading(
        pid: pid,
        status: ReadingStatus.error,
        time: now,
        raw: reply.raw,
        message: reply.status.description,
      );
    }
    final parsed = _parse(reply);
    final bytesNeeded = pid == Pids.monitorStatus ? 4 : def!.dataBytes;
    final candidates = parsed.messages
        .where(
          (m) =>
              m.data.length >= 2 + bytesNeeded &&
              m.data[0] == 0x41 &&
              m.data[1] == pid &&
              !m.partial,
        )
        .toList();
    if (candidates.isEmpty) {
      final negative = parsed.messages.any(
        (m) => m.data.isNotEmpty && m.data[0] == 0x7F,
      );
      log.warn(
        LogCategory.parser,
        'No valid 41 $pid frame in reply (${parsed.problems.join('; ')})',
      );
      return PidReading(
        pid: pid,
        status: negative ? ReadingStatus.unsupported : ReadingStatus.error,
        time: now,
        raw: reply.raw,
        message: negative
            ? 'Module rejected the request'
            : 'Malformed response',
      );
    }
    // Prefer the engine module when several modules answer.
    candidates.sort((a, b) => _ecuRank(a).compareTo(_ecuRank(b)));
    final m = candidates.first;
    final payload = m.data.sublist(2, 2 + bytesNeeded);
    final value = pid == Pids.monitorStatus
        ? MonitorStatus.decode(payload).dtcCount.toDouble()
        : def!.decode(payload);
    final text = def?.describe?.call(payload);
    log.debug(
      LogCategory.decode,
      '${def?.shortName ?? 'Monitor status'} = '
      '${text ?? '${value.toStringAsFixed(def?.decimals ?? 0)} ${def?.unit ?? 'DTCs'}'}'
      ' (${m.ecuLabel})',
    );
    return PidReading(
      pid: pid,
      status: ReadingStatus.live,
      time: now,
      value: value,
      ecu: m.ecuLabel,
      raw: reply.raw,
      text: text,
    );
  }

  /// Reads mode 01 PID 01 – check-engine light, number of stored emission
  /// DTCs and the readiness monitors.
  ///
  /// When several modules answer, codes are added up, the light is on if any
  /// module says so, and a test only counts as complete when no module
  /// reports it incomplete. The engine module's engine type decides how
  /// bytes C/D are read.
  Future<MonitorStatus?> readMonitorStatus() async {
    _requireReady();
    if (supported.knows(Pids.monitorStatus) &&
        !supported.supports(Pids.monitorStatus)) {
      return null;
    }
    final reply = await channel.send(
      '0101',
      retries: 1,
      accept: _answers(0x41, pid: 0x01),
    );
    if (!reply.isOk) return null;
    final parts =
        _parse(reply).messages
            .where(
              (m) =>
                  m.data.length >= 6 && m.data[0] == 0x41 && m.data[1] == 0x01,
            )
            .toList()
          ..sort((a, b) => _ecuRank(a).compareTo(_ecuRank(b)));
    if (parts.isEmpty) return null;
    var total = 0;
    var mil = false;
    final ignitionBit = parts.first.data[3] & 0x08;
    var b = ignitionBit;
    var c = 0;
    var d = 0;
    for (final m in parts) {
      final s = MonitorStatus.decode(m.data.sublist(2, 6));
      total += s.dtcCount;
      mil = mil || s.milOn;
      // Common tests: available bits 0–2, incomplete bits 4–6.
      b |= m.data[3] & 0x77;
      // Bytes C/D mean different tests for spark and compression engines.
      if ((m.data[3] & 0x08) == ignitionBit) {
        c |= m.data[4];
        d |= m.data[5];
      }
    }
    final readiness = MonitorStatus.decode([0, b, c, d]);
    return MonitorStatus(
      milOn: mil,
      dtcCount: total,
      ignition: readiness.ignition,
      monitors: readiness.monitors,
    );
  }

  /// Parameters [readFreezeFrame] asks for, when the frame holds them. Bank
  /// 2's trims (08, 09) matter for a bank 2 code such as P0174; a one-bank
  /// engine's frame doesn't list them, so they cost nothing there.
  static const List<int> freezeFramePids = [
    0x03,
    0x04,
    0x05,
    0x06,
    0x07,
    0x08,
    0x09,
    0x0B,
    0x0C,
    0x0D,
    0x0E,
    0x0F,
    0x10,
    0x11,
    0x42,
    0x1F,
  ];

  /// Reads freeze frame 0 (mode 02): the readings the vehicle saved when it
  /// stored a trouble code.
  ///
  /// Returns null when no module has a frame stored (`42 02 00 00 00`) or
  /// the vehicle does not answer mode 02. Parameters the frame does not hold
  /// are left out. The frame's parameter list and every value come only from
  /// the module that stored it: another module's snapshot (a transmission
  /// with its own frame, say) is never mixed in. Throws [ObdException] /
  /// [TransportException] only when the first request fails; if the scanner
  /// stops answering part-way, the values read so far are returned.
  Future<FreezeFrame?> readFreezeFrame() async {
    _requireReady();
    final trigger = await channel.send(
      '020200',
      retries: 1,
      accept: _answers(0x42, pid: 0x02),
    );
    if (!trigger.isOk) return null;
    ObdMessage? source;
    String? code;
    for (final m in _frameMessages(trigger, 0x02, 2)) {
      code = DtcCodec.decode(m.data[3], m.data[4]);
      if (code != null) {
        source = m;
        break;
      }
    }
    if (source == null) {
      log.info(LogCategory.decode, 'No freeze frame stored');
      return null;
    }

    // Which of PIDs 01–20 the frame holds. If this cannot be read from the
    // module that stored the frame, every parameter is tried and the ones
    // the frame lacks answer NO DATA – another module's list is no guide.
    Set<int>? holds;
    try {
      final bitmap = await channel.send(
        '020000',
        retries: 1,
        accept: _answers(0x42, pid: 0x00),
      );
      final frames = _frameMessages(bitmap, 0x00, 4, only: source.ecu);
      if (frames.isNotEmpty) {
        holds = SupportedPids.decodeBitmap(0x00, frames.first.data.sublist(3));
      }
    } on ObdException catch (e) {
      log.warn(LogCategory.decode, 'Freeze frame PID list: ${e.userMessage}');
    }

    final values = <int, double>{};
    for (final pid in freezeFramePids) {
      if (holds != null && pid <= 0x20 && !holds.contains(pid)) continue;
      final def = Pids.all[pid]!;
      final ElmReply reply;
      try {
        reply = await channel.send(
          '02${Pids.hex(pid)}00',
          retries: 1,
          accept: _answers(0x42, pid: pid),
        );
      } on ObdException catch (e) {
        // The scanner stopped answering: keep what was read rather than
        // spend several seconds on each remaining parameter.
        log.warn(
          LogCategory.decode,
          'Freeze frame read stopped at ${Pids.hex(pid)}: ${e.userMessage}',
        );
        break;
      }
      final frames = _frameMessages(
        reply,
        pid,
        def.dataBytes,
        only: source.ecu,
      );
      if (frames.isEmpty) continue;
      values[pid] = def.decode(frames.first.data.sublist(3));
    }
    log.info(
      LogCategory.decode,
      'Freeze frame for $code: ${values.length} value(s) (${source.ecuLabel})',
    );
    return FreezeFrame(
      triggerCode: code,
      values: Map.unmodifiable(values),
      readAt: DateTime.now(),
      ecu: source.ecuLabel,
    );
  }

  /// Complete `42 <pid> 00` (frame 0) messages in [reply] carrying at least
  /// [bytes] data bytes, the engine module's first. With [only], just that
  /// module's messages. Without headers every message has the address -1,
  /// so modules cannot be told apart and none are dropped.
  List<ObdMessage> _frameMessages(
    ElmReply reply,
    int pid,
    int bytes, {
    int? only,
  }) {
    if (!reply.isOk) return const [];
    return _parse(reply).messages
        .where(
          (m) =>
              !m.partial &&
              (only == null || m.ecu == only) &&
              m.data.length >= 3 + bytes &&
              m.data[0] == 0x42 &&
              m.data[1] == pid &&
              m.data[2] == 0x00,
        )
        .toList()
      ..sort((a, b) => _ecuRank(a).compareTo(_ecuRank(b)));
  }

  Future<DtcReadResult> readDtcs(DtcStatus kind) async {
    _requireReady();
    final (mode, responseService) = switch (kind) {
      DtcStatus.stored => ('03', 0x43),
      DtcStatus.pending => ('07', 0x47),
      DtcStatus.permanent => ('0A', 0x4A),
    };
    var reply = await channel.send(
      mode,
      // Permanent codes came with 2010-on (CAN) cars, which answer quickly:
      // the channel's usual wait is plenty, and a car or scanner that
      // ignores the request holds the scan up for less.
      timeout: kind == DtcStatus.permanent ? null : const Duration(seconds: 6),
      retries: 1,
      accept: _answers(responseService),
    );
    // Slow ISO 9141 / KWP modules often miss the first request while they
    // wake up. Ask once more, with more patience, before giving up. Mode 0A
    // legitimately gets no answer on many vehicles, so it is not retried.
    if (reply.status == ElmStatus.noData && kind != DtcStatus.permanent) {
      log.warn(
        LogCategory.decode,
        'No answer to mode $mode – asking once more',
      );
      reply = await channel.send(
        mode,
        timeout: const Duration(seconds: 12),
        retries: 1,
        accept: _answers(responseService),
      );
    }
    if (reply.status == ElmStatus.noData) {
      return DtcReadResult(
        status: kind,
        codes: const [],
        respondingModules: const [],
        rawStatus: reply.status,
        problems: const ['No module answered this request.'],
      );
    }
    // Some scanners don't know mode 0A and answer "?". Like NO DATA, that
    // leaves permanent codes unreported – unknown, never "none".
    if (kind == DtcStatus.permanent &&
        reply.status == ElmStatus.unknownCommand) {
      return DtcReadResult(
        status: kind,
        codes: const [],
        respondingModules: const [],
        rawStatus: reply.status,
        problems: const ['The scanner doesn’t support this request.'],
      );
    }
    if (!reply.isOk) {
      _throwIfVehicleUnreachable(reply);
    }
    final parsed = _parse(reply);
    final codes = <DiagnosticTroubleCode>[];
    final modules = <String>[];
    final problems = [...parsed.problems];
    for (final m in parsed.messages) {
      if (m.data.isEmpty) continue;
      if (m.data[0] == 0x7F) {
        problems.add('${m.ecuLabel} rejected the request (not supported).');
        continue;
      }
      if (m.data[0] != responseService) continue;
      modules.add(m.ecuLabel);
      // CAN responses carry a DTC-count byte after the service byte
      // (length 2 + 2n); legacy responses do not (length 1 + 6k).
      final skip = (m.data.length - 1).isOdd ? 2 : 1;
      if (m.partial) problems.add('Incomplete response from ${m.ecuLabel}.');
      final payload = m.data.length > skip
          ? m.data.sublist(skip)
          : const <int>[];
      for (final code in DtcCodec.decodeAll(payload)) {
        final dtc = DiagnosticTroubleCode(
          code: code,
          status: kind,
          ecu: m.ecu,
          ecuLabel: m.ecuLabel,
        );
        if (!codes.contains(dtc)) codes.add(dtc);
      }
    }
    log.info(
      LogCategory.decode,
      '${kind.label} DTCs: ${codes.isEmpty ? 'none' : codes.map((c) => c.code).join(', ')}',
    );
    return DtcReadResult(
      status: kind,
      codes: codes,
      respondingModules: modules,
      problems: problems,
      rawStatus: reply.status,
    );
  }

  /// Asks the vehicle to clear its codes (mode 04). This also erases the
  /// freeze frame, turns the check-engine light off and resets the emissions
  /// self-tests. Permanent codes stay.
  ///
  /// Sent once and never repeated. Throws [ObdException] when every module
  /// that answered turned it down ([ObdFailure.conditionsNotCorrect] or
  /// [ObdFailure.rejected]) or the scanner doesn't know the request
  /// ([ObdFailure.unsupported]), and [TransportException] when the link
  /// fails. When only some modules agree this is [ClearDtcsReply.accepted]:
  /// reading the codes again shows what is left.
  Future<ClearDtcsReply> clearDtcs() async {
    _requireReady();
    final ElmReply reply;
    try {
      reply = await channel.sendClearCodes(
        timeout: const Duration(seconds: 10),
        accept: _answers(0x44),
      );
    } on ObdException catch (e) {
      if (e.failure != ObdFailure.timeout) rethrow;
      log.warn(LogCategory.decode, 'Clear codes: no answer in time');
      return ClearDtcsReply.unconfirmed;
    }
    if (reply.status == ElmStatus.unknownCommand) {
      throw ObdException(
        ObdFailure.unsupported,
        'This scanner can’t clear codes.',
        detail: reply.status.description,
      );
    }
    final refusals = <int>[];
    if (reply.isOk) {
      for (final m in _parse(reply).messages) {
        if (m.data.isEmpty) continue;
        if (m.data[0] == 0x44) {
          log.info(LogCategory.decode, 'Codes cleared by ${m.ecuLabel}');
          return ClearDtcsReply.accepted;
        }
        // 7F 04 <reason>. 78 means "still working on it", not a refusal.
        if (m.data.length >= 3 &&
            m.data[0] == 0x7F &&
            m.data[1] == 0x04 &&
            m.data[2] != 0x78) {
          refusals.add(m.data[2]);
        }
      }
    }
    if (refusals.isEmpty) {
      log.warn(
        LogCategory.decode,
        'Clear codes not confirmed: ${reply.status.name}',
      );
      return ClearDtcsReply.unconfirmed;
    }
    final detail = refusals
        .map(
          (r) => '7F 04 ${r.toRadixString(16).padLeft(2, '0').toUpperCase()}',
        )
        .join(', ');
    log.warn(LogCategory.decode, 'Clear codes refused: $detail');
    if (refusals.contains(0x22)) {
      throw ObdException(
        ObdFailure.conditionsNotCorrect,
        'Your car won’t clear its codes right now. Turn the engine off, '
        'leave the ignition on, and try again.',
        detail: detail,
      );
    }
    throw ObdException(
      ObdFailure.rejected,
      'Your car turned down the request to clear its codes.',
      detail: detail,
    );
  }

  /// Reads the VIN (mode 09 PID 02). Returns null when unsupported.
  /// The VIN is never written to the diagnostic log.
  Future<String?> readVin() async {
    _requireReady();
    final reply = await channel.send(
      '0902',
      timeout: const Duration(seconds: 6),
      retries: 1,
      accept: _answers(0x49, pid: 0x02),
    );
    if (!reply.isOk) return null;
    for (final m in _parse(reply).messages) {
      if (m.data.length < 3 || m.data[0] != 0x49 || m.data[1] != 0x02) continue;
      final chars = m.data
          .sublist(2)
          .where((b) => b >= 0x30 && b <= 0x5A)
          .map(String.fromCharCode)
          .join();
      if (chars.length >= 17) {
        final vin = chars.substring(chars.length - 17);
        if (RegExp(r'^[A-HJ-NPR-Z0-9]{17}$').hasMatch(vin)) return vin;
      }
    }
    return null;
  }

  /// Voltage measured by the adapter at OBD pin 16 (battery feed).
  ///
  /// [timeout] bounds the wait for this one reply (the channel's default
  /// when null). A tight sampler such as the battery test's starting step
  /// passes a short one, so a single missed reply costs a moment rather
  /// than the usual few seconds. That includes the wait, before the next
  /// request, for the lost reply to turn up after all: the scanner answers
  /// `ATRV` from its own pin, without asking the car, so a reply not back
  /// within [timeout] is lost, not held up, and waiting as long again is
  /// plenty. A late answer from the vehicle is never taken for the voltage.
  Future<double?> readAdapterVoltage({Duration? timeout}) async {
    final r = await channel.send(
      'ATRV',
      timeout: timeout,
      resync: timeout,
      accept: (reply) => reply.lines.isEmpty || !reply.lines.every(_isBusFrame),
    );
    if (!r.isOk || r.lines.isEmpty) return null;
    final m = RegExp(
      r'(\d{1,2}(?:\.\d{1,2})?)\s*V',
      caseSensitive: false,
    ).firstMatch(r.lines.first);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  // ------------------------------------------------------------- helpers --

  FrameParseResult _parse(ElmReply reply) {
    final parsed = FrameParser.parse(reply.lines, protocol);
    for (final p in parsed.problems) {
      log.warn(LogCategory.parser, p);
    }
    if (reply.corruptLines.isNotEmpty) {
      log.warn(
        LogCategory.parser,
        'Adapter flagged ${reply.corruptLines.length} corrupt frame(s)',
      );
    }
    return parsed;
  }

  /// Predicate for [ElmChannel.send]: does [reply] answer a request whose
  /// positive response starts with [service] (and, for modes 01/09, [pid])?
  /// A reply that cannot be parsed at all is let through so the caller can
  /// report it as malformed rather than waiting for a timeout – except the
  /// scanner's own voltage reading, the late answer to an `ATRV`, which
  /// never answers the vehicle.
  bool Function(ElmReply) _answers(int service, {int? pid}) => (reply) {
    final messages = FrameParser.parse(reply.lines, protocol).messages;
    if (messages.isEmpty) {
      return reply.lines.isEmpty || !reply.lines.every(_isVoltage);
    }
    return messages.any((m) {
      if (m.data.isEmpty) return false;
      if (m.data[0] == 0x7F) {
        return m.data.length > 1 && m.data[1] == service - 0x40;
      }
      if (m.data[0] != service) return false;
      return pid == null || (m.data.length > 1 && m.data[1] == pid);
    });
  };

  static final RegExp _voltage = RegExp(
    r'^\d{1,2}(\.\d{1,2})?V$',
    caseSensitive: false,
  );
  static final RegExp _busFrame = RegExp(
    r'^([0-9A-F]{6,}|[0-9A-F]:[0-9A-F]+)$',
  );

  /// A line such as `12.4V`: the scanner's reading of its own pin.
  static bool _isVoltage(String line) =>
      _voltage.hasMatch(line.replaceAll(' ', ''));

  /// A line of hex – a service byte, a PID and data at the least, with or
  /// without headers, spaces or an ISO-TP index: data from the vehicle bus,
  /// never the scanner's own voltage.
  static bool _isBusFrame(String line) =>
      _busFrame.hasMatch(line.replaceAll(' ', '').toUpperCase());

  static int _ecuRank(ObdMessage m) => switch (m.ecu) {
    0x7E8 || 0x10 => 0,
    _ => 1,
  };

  void _requireReady() {
    if (!_initialised) {
      throw const ObdException(
        ObdFailure.notReady,
        'Diagnostic session is not initialised.',
      );
    }
  }

  Future<void> close() => channel.close();
}
