import 'package:flutter/services.dart';

/// Thin wrapper so every interaction uses the same, restrained haptic
/// vocabulary (and tests / web never crash on it).
class Haptics {
  const Haptics._();

  /// A tap on a card or button.
  static void tap() => _safe(HapticFeedback.selectionClick);

  /// Switching tabs / toggling.
  static void select() => _safe(HapticFeedback.selectionClick);

  /// Something finished successfully (connected, signed in, saved).
  static void success() => _safe(HapticFeedback.lightImpact);

  /// Something needs attention (error, warning).
  static void warn() => _safe(HapticFeedback.mediumImpact);

  static void _safe(Future<void> Function() f) {
    try {
      f();
    } catch (_) {}
  }
}
