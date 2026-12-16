import 'package:flutter/material.dart';

import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../widgets/design_system.dart';

/// Status colour for a guidance level: the severity scale used wherever a
/// code's urgency is shown. Always paired with the level's words.
Color guidanceColor(GuidanceLevel l) => switch (l) {
  GuidanceLevel.checkSoon => BrandColors.yellow,
  GuidanceLevel.inspectPromptly => BrandColors.caution,
  GuidanceLevel.stopAndInspect => BrandColors.danger,
};

/// Icon for a guidance level, used beside its colour and words.
IconData guidanceIcon(GuidanceLevel l) => switch (l) {
  GuidanceLevel.checkSoon => Icons.schedule_rounded,
  GuidanceLevel.inspectPromptly => Icons.warning_amber_rounded,
  GuidanceLevel.stopAndInspect => Icons.error_outline_rounded,
};

/// The most urgent guidance among [codes], or null when there are none.
GuidanceLevel? mostUrgent(Iterable<DiagnosticTroubleCode> codes) {
  GuidanceLevel? worst;
  for (final c in codes) {
    final level = DtcGuidance.forCode(c).level;
    if (worst == null || level.index > worst.index) worst = level;
  }
  return worst;
}
