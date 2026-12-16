import 'package:flutter/foundation.dart';

import '../obd/pids.dart';

/// Mode 02 freeze frame 0: the readings the engine module saved at the
/// moment it stored a trouble code. These are the vehicle's own numbers
/// from that moment – not live values, and not estimates.
@immutable
class FreezeFrame {
  const FreezeFrame({
    required this.triggerCode,
    required this.values,
    required this.readAt,
    this.ecu,
  });

  /// The code that caused the frame to be stored, e.g. `P0301`.
  final String? triggerCode;

  /// Decoded values by mode 01 PID number (same formulas and units as
  /// [Pids.all]). Parameters the frame does not hold are absent, never zero.
  final Map<int, double> values;

  /// When the app read the frame from the vehicle (not when it was stored).
  final DateTime readAt;

  /// Module that stored the frame, e.g. "ECU 7E8 (usually engine)".
  final String? ecu;

  bool get isEmpty => values.isEmpty;

  double? value(int pid) => values[pid];

  double? valueByKey(String key) {
    final pid = Pids.pidForKey(key);
    return pid == null ? null : values[pid];
  }

  /// Values keyed by [PidDefinition.key], so saved files stay readable.
  Map<String, Object?> toJson() => {
    'triggerCode': triggerCode,
    'values': {
      for (final e in values.entries)
        if (Pids.all[e.key] case final def?) def.key: e.value,
    },
    'readAt': readAt.toIso8601String(),
    'ecu': ecu,
  };

  /// Unknown keys are dropped rather than guessed.
  factory FreezeFrame.fromJson(Map<String, dynamic> j) {
    final raw = (j['values'] as Map?) ?? const {};
    return FreezeFrame(
      triggerCode: j['triggerCode'] as String?,
      values: {
        for (final e in raw.entries)
          if (Pids.pidForKey('${e.key}') case final pid?)
            if (e.value case final num v) pid: v.toDouble(),
      },
      readAt:
          DateTime.tryParse(j['readAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      ecu: j['ecu'] as String?,
    );
  }
}
