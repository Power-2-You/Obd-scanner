import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';

import '../core/config/app_config.dart';
import '../core/privacy/consent_repository.dart';
import '../core/telemetry/redactor.dart';
import '../core/telemetry/telemetry.dart';
import 'cloud_gateway.dart';

/// Batches telemetry events and sends them to the backend – but only while the
/// user has switched on usage analytics. Consent is re-checked on every event
/// AND again at send time, so withdrawing consent drops anything still queued.
///
/// Events carry a random per-install id, never the account, VIN, device
/// name or free text.
class CloudTelemetrySink with WidgetsBindingObserver implements TelemetrySink {
  CloudTelemetrySink({
    required this.gateway,
    required this.consent,
    this.maxBatch = 25,
    this.flushEvery = const Duration(seconds: 30),
    this.maxQueue = 300,
    bool observeLifecycle = true,
  }) {
    _timer = Timer.periodic(flushEvery, (_) => flush());
    if (observeLifecycle) WidgetsBinding.instance.addObserver(this);
  }

  final CloudGateway gateway;
  final ConsentRepository consent;
  final int maxBatch;
  final int maxQueue;
  final Duration flushEvery;

  final String sessionId = const Uuid().v4();
  final List<Map<String, Object?>> _queue = [];
  Timer? _timer;
  bool _flushing = false;

  @visibleForTesting
  List<Map<String, Object?>> get queued => List.unmodifiable(_queue);

  bool get _allowed => consent.allows(ConsentKind.usageAnalytics);

  @override
  void event(String name, Map<String, Object> properties) {
    if (!_allowed) {
      if (_queue.isNotEmpty) _queue.clear(); // consent withdrawn
      return;
    }
    _enqueue(name, properties);
  }

  @override
  void error(Object error, StackTrace? stack, {String? context}) {
    if (!_allowed) return;
    // Type only: messages can contain data we must not collect.
    _enqueue('app.error', {
      'context': context ?? 'unknown',
      'type': error.runtimeType.toString(),
    });
  }

  void _enqueue(String name, Map<String, Object> properties) {
    if (_queue.length >= maxQueue) _queue.removeAt(0);
    _queue.add({
      'ts': DateTime.now().toUtc().toIso8601String(),
      'install_id': consent.installId,
      'session_id': sessionId,
      'name': name.length > 64 ? name.substring(0, 64) : name,
      'props': {
        for (final e in properties.entries)
          e.key: e.value is String ? Redactor.text(e.value as String) : e.value,
      },
      'app_version': AppConfig.appVersion,
      'platform': defaultTargetPlatform.name,
    });
    if (_queue.length >= maxBatch) unawaited(flush());
  }

  Future<void> flush() async {
    if (_flushing || _queue.isEmpty) return;
    if (!_allowed) {
      _queue.clear();
      return;
    }
    _flushing = true;
    final batch = _queue.take(maxBatch * 2).toList();
    try {
      await gateway.insertEvents(batch);
      _queue.removeRange(0, math.min(batch.length, _queue.length));
    } catch (_) {
      // Keep the batch and retry on the next tick; the queue is capped.
    } finally {
      _flushing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(flush());
    }
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
