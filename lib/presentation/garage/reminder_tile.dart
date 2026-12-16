import 'package:flutter/material.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';

/// One reminder: what it is, when it is due (closest limit first), a status
/// pill when it needs attention, and how far through its interval it is.
/// A flat row – group several in one card with hairlines between them.
class ReminderTile extends StatelessWidget {
  const ReminderTile({
    super.key,
    required this.due,
    this.odometerAt,
    this.onTap,
    this.trailing,
    this.showProgress = true,
    this.padding = const EdgeInsets.symmetric(
      horizontal: Space.l,
      vertical: Space.m,
    ),
  });

  final ReminderDue due;

  /// When the vehicle's odometer was last read, for the "update it" note.
  final DateTime? odometerAt;
  final VoidCallback? onTap;

  /// A control after the row (e.g. a switch), kept out of the row's own
  /// tap target and spoken separately. Replaces the chevron.
  final Widget? trailing;
  final bool showProgress;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = due.reminder;
    final off = !r.enabled;
    final colour = off ? null : CareFormat.statusColor(due.status);
    final label = off ? 'Off' : CareFormat.statusLabel(due);
    // The row line already says what to do when nothing is scheduled.
    final note = off || due.reason == UnknownReason.notScheduled
        ? null
        : CareFormat.dueNote(due, odometerAt: odometerAt);
    final progress = due.progress;
    final showBar =
        showProgress &&
        !off &&
        progress != null &&
        due.status != ReminderStatus.unknown;

    Widget row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ServiceBadge(type: r.type, color: colour),
        const SizedBox(width: Space.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.displayTitle,
                style: text.titleMedium?.copyWith(
                  color: off ? BrandColors.muted : null,
                ),
              ),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (label != null)
                    Pill(label, color: colour ?? BrandColors.muted),
                  Text(CareFormat.rowLine(due), style: text.bodySmall),
                ],
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(note, style: text.bodySmall),
                ),
              if (showBar)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: DueBar(
                    fraction: progress,
                    color: colour ?? BrandColors.yellow,
                  ),
                ),
            ],
          ),
        ),
        if (onTap != null && trailing == null) ...[
          const SizedBox(width: Space.s),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
          ),
        ],
      ],
    );
    row = Padding(
      padding: trailing == null ? padding : padding.copyWith(right: Space.s),
      child: row,
    );

    final spoken = off
        ? '${r.displayTitle}. Off. ${CareFormat.rowLine(due)}'
        : CareFormat.spoken(due, odometerAt: odometerAt);
    final Widget main = onTap == null
        ? Semantics(
            container: true,
            label: spoken,
            excludeSemantics: true,
            child: row,
          )
        : Semantics(
            button: true,
            label: spoken,
            excludeSemantics: true,
            onTap: onTap,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () {
                  Haptics.tap();
                  onTap!();
                },
                child: row,
              ),
            ),
          );
    if (trailing == null) return main;
    return Row(
      children: [
        Expanded(child: main),
        Padding(
          padding: EdgeInsets.only(right: padding.right - Space.xs),
          child: trailing,
        ),
      ],
    );
  }
}

/// How far through its interval a reminder is: a slim track filling toward
/// the due point. Decorative – the row around it says it in words.
class DueBar extends StatelessWidget {
  const DueBar({super.key, required this.fraction, required this.color});

  /// 0 just after it was done, 1 when due; clamped for drawing.
  final double fraction;
  final Color color;

  static const double height = 4;

  @override
  Widget build(BuildContext context) {
    final target = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: target),
        duration: Motion.of(context, Motion.slow),
        curve: Motion.enter,
        builder: (_, f, _) => CustomPaint(
          size: const Size.fromHeight(height),
          painter: _DueBarPainter(fraction: f, color: color),
        ),
      ),
    );
  }
}

class _DueBarPainter extends CustomPainter {
  const _DueBarPainter({required this.fraction, required this.color});
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = BrandColors.track,
    );
    if (fraction <= 0) return;
    // A sliver of a start is still drawn round, never as a speck.
    final w = (size.width * fraction).clamp(size.height, size.width);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_DueBarPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// A service type's glyph in a small raised well; tinted when its reminder
/// needs attention.
class ServiceBadge extends StatelessWidget {
  const ServiceBadge({
    super.key,
    required this.type,
    this.color,
    this.size = 40,
  });
  final ServiceType type;

  /// A status colour, or null for the quiet default.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c?.withValues(alpha: 0.14),
          gradient: c == null ? Surfaces.raised : null,
        ),
        child: Icon(
          serviceIcon(type),
          size: size * 0.5,
          color: c ?? BrandColors.lightGrey,
        ),
      ),
    );
  }
}
