import 'package:flutter/material.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';

/// Logged services on a quiet rail, newest first: what was done, when, at
/// what odometer, what it cost and where. Each entry opens for editing.
class ServiceTimeline extends StatelessWidget {
  const ServiceTimeline({
    super.key,
    required this.records,
    required this.onOpen,
  });

  /// Newest first.
  final List<ServiceRecord> records;
  final ValueChanged<ServiceRecord> onOpen;

  @override
  Widget build(BuildContext context) {
    return MghCard(
      padding: const EdgeInsets.symmetric(vertical: Space.s),
      child: Column(
        children: [
          for (final (i, r) in records.indexed)
            _Entry(
              key: ValueKey(r.id),
              record: r,
              first: i == 0,
              last: i == records.length - 1,
              onTap: () => onOpen(r),
            ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    super.key,
    required this.record,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final ServiceRecord record;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = record;
    final meta = [
      CareFormat.date(r.date),
      if (r.odometerKm != null) CareFormat.km(r.odometerKm!),
    ].join(' · ');
    final cost = r.cost == null ? null : CareFormat.money(r.cost!);
    final spoken = [
      r.displayTitle,
      CareFormat.date(r.date),
      if (r.odometerKm != null) 'at ${CareFormat.km(r.odometerKm!)}',
      ?cost,
      ?r.workshop,
      ?r.notes,
    ].join('. ');

    return Semantics(
      button: true,
      label: spoken,
      hint: 'Edit',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 44,
                child: CustomPaint(
                  painter: _RailPainter(
                    first: first,
                    last: last,
                    lit: first,
                    // Level with the middle of the title's first line.
                    dotY:
                        12 + MediaQuery.textScalerOf(context).scale(16) * 0.68,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 12, Space.l, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title left, cost right; the cost moves under the
                      // title when both do not fit (large text).
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: Space.m,
                          children: [
                            Text(r.displayTitle, style: text.titleMedium),
                            if (cost != null)
                              Text(
                                cost,
                                style: text.titleMedium?.copyWith(
                                  fontFeatures: AppTheme.tabular,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(meta, style: text.bodySmall),
                      if (r.workshop != null)
                        Text(r.workshop!, style: text.bodySmall),
                      if (r.notes != null)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Text(
                            r.notes!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: BrandColors.lightGrey,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rail: a dot level with the entry's title, joined to its neighbours.
/// The latest entry's dot is gold. Decorative.
class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.first,
    required this.last,
    required this.lit,
    required this.dotY,
  });

  final bool first;
  final bool last;
  final bool lit;
  final double dotY;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final line = Paint()
      ..color = BrandColors.track
      ..strokeWidth = 2;
    if (!first) canvas.drawLine(Offset(x, 0), Offset(x, dotY), line);
    if (!last) canvas.drawLine(Offset(x, dotY), Offset(x, size.height), line);
    if (lit) {
      canvas.drawCircle(
        Offset(x, dotY),
        9,
        Paint()..color = BrandColors.yellow.withValues(alpha: 0.18),
      );
    }
    canvas.drawCircle(
      Offset(x, dotY),
      lit ? 5 : 4,
      Paint()..color = lit ? BrandColors.yellow : BrandColors.faint,
    );
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.first != first ||
      old.last != last ||
      old.lit != lit ||
      old.dotY != dotY;
}
