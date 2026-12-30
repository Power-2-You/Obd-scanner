import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_exception.dart';
import '../../core/telemetry/diagnostic_log.dart';
import '../../core/telemetry/redactor.dart';
import '../../transport/obd_transport.dart';
import '../parsing/elm_reply.dart';
import '../parsing/response_framer.dart';
import 'command_policy.dart';

/// One command/response exchange, kept for the developer screen.
@immutable
class ExchangeRecord {
  const ExchangeRecord({
    required this.time,
    required this.command,
    required this.response,
    required this.status,
    required this.elapsed,
    this.error,
  });

  final DateTime time;
  final String command;

  /// Redacted raw response.
  final String response;
  final ElmStatus? status;
  final Duration elapsed;
  final String? error;
}

/// Serial command channel to an ELM327-compatible interpreter.
///
/// * Commands are strictly serialised – the ELM327 processes one at a time.
/// * Each command has a timeout. After a timeout the channel resynchronises by
///   waiting for the late prompt before sending anything else, so a late
///   response is not attributed to the next command. The wait is bounded by
///   [resyncWindow] and by the timed-out command's own `resync` (twice its
///   timeout unless it says otherwise), so a quick request whose reply was
///   lost does not stall the next one for seconds.
/// * Callers can pass an `accept` predicate. A reply that carries data but
///   fails it (for example the late answer to an earlier request) is dropped
///   and the channel keeps waiting for the real reply within the timeout.
///   That also covers a reply later than the resync wait, unless it answers
///   the very same request (the same command sent again).
/// * Transient adapter errors (BUS BUSY, STOPPED, …) and timeouts can be
///   retried a bounded number of times.
/// * Every command is checked against [CommandPolicy] and refused unless the
///   transport is a confirmed ELM327 serial channel. Clearing codes has its
///   own method, [sendClearCodes]; [send] refuses it.
class ElmChannel {
  ElmChannel({
    required this.transport,
    required this.log,
    this.resyncWindow = const Duration(seconds: 4),
    this.defaultTimeout = const Duration(seconds: 3),
    this.historyCapacity = 300,
  }) {
    _sub = transport.incoming.listen(_onBytes);
    _stateSub = transport.stateChanges.listen((s) {
      if (s == LinkState.disconnected) _failPending();
    });
  }

  final ObdTransport transport;
  final DiagnosticLog log;
  final Duration resyncWindow;

  /// Used by [send] when the caller gives no timeout.
  final Duration defaultTimeout;
  final int historyCapacity;

  final ResponseFramer _framer = ResponseFramer();
  final ListQueue<ExchangeRecord> _history = ListQueue();
  late final StreamSubscription<Uint8List> _sub;
  late final StreamSubscription<LinkState> _stateSub;

  _Pending? _pending;
  Completer<void>? _latePrompt;
  bool _awaitingLatePrompt = false;

  /// How long to wait for the late prompt of the command that last timed
  /// out (see [send]'s `resync`).
  Duration? _lateWait;
  Future<void> _tail = Future.value();
  bool _closed = false;

  int commandsSent = 0;
  int timeouts = 0;

  List<ExchangeRecord> get history => List.unmodifiable(_history);

  /// Queues [command]. Completes with the parsed reply, or throws
  /// [ObdException] / [TransportException].
  ///
  /// [accept] is consulted for every reply that carries data. Returning false
  /// drops that reply (it belongs to some other request) and keeps waiting.
  /// Replies with no data (NO DATA, UNABLE TO CONNECT, …) always pass through.
  ///
  /// [resync] bounds how long, should [command] time out, the channel then
  /// waits for its late reply before sending anything else: twice [timeout]
  /// when not given, and never more than [resyncWindow]. A request answered
  /// by the scanner itself, whose reply is lost rather than held up by the
  /// car, can pass a shorter one.
  Future<ElmReply> send(
    String command, {
    Duration? timeout,
    int retries = 0,
    bool Function(ElmReply reply)? accept,
    Duration? resync,
  }) => _enqueue(command, timeout, retries, accept, resync);

  /// Sends mode 04 – clear trouble codes – and nothing else. The only way
  /// that request leaves the app. It is never repeated: after a timeout or a
  /// bus error the car may already have cleared its codes.
  Future<ElmReply> sendClearCodes({
    Duration? timeout,
    bool Function(ElmReply reply)? accept,
  }) => _enqueue(
    CommandPolicy.clearCodesCommand,
    timeout,
    0,
    accept,
    null,
    clearCodes: true,
  );

  Future<ElmReply> _enqueue(
    String command,
    Duration? timeout,
    int retries,
    bool Function(ElmReply reply)? accept,
    Duration? resync, {
    bool clearCodes = false,
  }) {
    final result = Completer<ElmReply>();
    final wait = timeout ?? defaultTimeout;
    final lateWait = resync ?? wait * 2;
    _tail = _tail.then((_) async {
      try {
        result.complete(
          await _sendWithRetries(
            command,
            wait,
            retries,
            accept,
            lateWait < resyncWindow ? lateWait : resyncWindow,
            clearCodes,
          ),
        );
      } catch (e, st) {
        result.completeError(e, st);
      }
    });
    return result.future;
  }

  Future<ElmReply> _sendWithRetries(
    String command,
    Duration timeout,
    int retries,
    bool Function(ElmReply reply)? accept,
    Duration resync,
    bool clearCodes,
  ) async {
    var attempt = 0;
    while (true) {
      try {
        final reply = await _sendOnce(
          command,
          timeout,
          accept,
          resync,
          clearCodes,
        );
        if (reply.status.isTransient && attempt < retries) {
          attempt++;
          log.warn(
            LogCategory.tx,
            'Retrying $command after ${reply.status.name} (attempt ${attempt + 1})',
          );
          continue;
        }
        return reply;
      } on ObdException catch (e) {
        if (e.failure == ObdFailure.timeout && attempt < retries) {
          attempt++;
          log.warn(
            LogCategory.tx,
            'Retrying $command after timeout (attempt ${attempt + 1})',
          );
          continue;
        }
        rethrow;
      }
    }
  }

  Future<ElmReply> _sendOnce(
    String command,
    Duration timeout,
    bool Function(ElmReply reply)? accept,
    Duration resync,
    bool clearCodes,
  ) async {
    if (_closed) {
      throw const ObdException(ObdFailure.notReady, 'Scanner session closed.');
    }
    final permitted = clearCodes
        ? command == CommandPolicy.clearCodesCommand
        : CommandPolicy.isAllowed(command);
    if (!permitted) {
      log.error(LogCategory.tx, 'BLOCKED by command policy: $command');
      throw ObdException(
        ObdFailure.commandBlocked,
        'This command is not permitted by the app safety policy.',
        detail: command,
      );
    }
    if (!transport.carriesElmSerial) {
      log.error(
        LogCategory.tx,
        'BLOCKED: transport is not a confirmed ELM327 channel ($command)',
      );
      throw const ObdException(
        ObdFailure.commandBlocked,
        'This device has not been verified as an OBD scanner, so no commands '
        'were sent.',
      );
    }
    if (transport.state != LinkState.connected) {
      throw const ObdException(
        ObdFailure.notReady,
        'Scanner is not connected.',
      );
    }

    if (_awaitingLatePrompt) await _waitForLatePrompt();

    _framer.reset();
    final pending = _Pending(command, accept);
    _pending = pending;
    final started = DateTime.now();
    final sw = Stopwatch()..start();

    log.info(LogCategory.tx, '> $command');
    commandsSent++;
    try {
      await transport.write(Uint8List.fromList(ascii.encode('$command\r')));
    } catch (e) {
      _pending = null;
      _record(started, command, '', null, sw.elapsed, 'write failed: $e');
      throw TransportException(
        TransportFailure.writeFailed,
        'Could not send to the scanner.',
        detail: '$e',
      );
    }

    final String raw;
    try {
      raw = await pending.completer.future.timeout(timeout);
    } on TimeoutException {
      _pending = null;
      _awaitingLatePrompt = true;
      _lateWait = resync;
      timeouts++;
      log.warn(
        LogCategory.rx,
        'Timeout after ${timeout.inMilliseconds} ms waiting for $command',
      );
      _record(started, command, _framer.pending, null, sw.elapsed, 'timeout');
      throw ObdException(
        ObdFailure.timeout,
        'The scanner did not respond in time.',
        detail: command,
      );
    }

    final reply = ElmReply.parse(command, raw);
    final shown = Redactor.isSensitiveCommand(command)
        ? '[${reply.lines.length} line(s) – identifying data not logged]'
        : _printable(raw);
    log.info(
      LogCategory.rx,
      '< $shown  [${reply.status.name}, '
      '${sw.elapsedMilliseconds} ms]',
    );
    _record(started, command, shown, reply.status, sw.elapsed, null);
    return reply;
  }

  void _onBytes(Uint8List bytes) {
    final responses = _framer.add(bytes);
    if (_framer.overflowed) {
      log.warn(LogCategory.rx, 'Receive buffer overflow – data discarded');
    }
    for (final r in responses) {
      final p = _pending;
      if (p != null && !p.completer.isCompleted) {
        if (!p.accepts(r)) {
          log.warn(
            LogCategory.rx,
            'Dropped a reply that does not answer ${p.command}: '
            '${Redactor.text(_printable(r))}',
          );
          continue;
        }
        _pending = null;
        p.completer.complete(r);
      } else if (_awaitingLatePrompt) {
        _awaitingLatePrompt = false;
        log.debug(LogCategory.rx, 'Discarded late response: ${_printable(r)}');
        final lp = _latePrompt;
        if (lp != null && !lp.isCompleted) lp.complete();
      } else {
        log.debug(LogCategory.rx, 'Unsolicited data: ${_printable(r)}');
      }
    }
  }

  Future<void> _waitForLatePrompt() async {
    final c = Completer<void>();
    _latePrompt = c;
    try {
      await c.future.timeout(_lateWait ?? resyncWindow);
    } on TimeoutException {
      log.debug(LogCategory.rx, 'No late prompt; continuing');
    } finally {
      _latePrompt = null;
      _awaitingLatePrompt = false;
    }
  }

  void _failPending() {
    final p = _pending;
    _pending = null;
    if (p != null && !p.completer.isCompleted) {
      p.completer.completeError(
        const TransportException(
          TransportFailure.disconnected,
          'The scanner disconnected.',
        ),
      );
    }
  }

  void _record(
    DateTime time,
    String command,
    String response,
    ElmStatus? status,
    Duration elapsed,
    String? error,
  ) {
    _history.addLast(
      ExchangeRecord(
        time: time,
        command: command,
        response: Redactor.text(response),
        status: status,
        elapsed: elapsed,
        error: error,
      ),
    );
    while (_history.length > historyCapacity) {
      _history.removeFirst();
    }
  }

  static String _printable(String raw) =>
      raw.replaceAll('\r', '⏎').replaceAll('\n', '').trim();

  Future<void> close() async {
    _closed = true;
    _failPending();
    await _sub.cancel();
    await _stateSub.cancel();
  }
}

/// The request currently awaiting its reply.
class _Pending {
  _Pending(this.command, this.accept);

  final String command;
  final bool Function(ElmReply reply)? accept;
  final Completer<String> completer = Completer<String>();

  /// Whether [raw] may answer [command]. Anything the predicate cannot judge
  /// (status-only replies, a throwing predicate) is let through so a real
  /// answer is never withheld from the caller.
  bool accepts(String raw) {
    final check = accept;
    if (check == null) return true;
    final reply = ElmReply.parse(command, raw);
    if (!reply.isOk) return true;
    try {
      return check(reply);
    } catch (_) {
      return true;
    }
  }
}
