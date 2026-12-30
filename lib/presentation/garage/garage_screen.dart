import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../cloud/sync_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../dtc/dtc.dart';
import '../../history/diagnostic_report.dart';
import '../../history/history_repository.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../account/account_screen.dart';
import '../motion/reveal.dart';
import '../report/report_screen.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import '../widgets/tab_header.dart';
import 'care_format.dart';
import 'garage_notices.dart';
import 'vehicle_detail_screen.dart';
import 'vehicle_editor_screen.dart';

/// The Garage tab: your vehicles, then your recent reports.
class GarageScreen extends StatelessWidget {
  const GarageScreen({super.key});

  static const _maxReports = 20;

  void _add(BuildContext context) {
    Haptics.tap();
    VehicleEditorScreen.open(context);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<VehicleRepository>();
    final history = context.watch<HistoryRepository>();
    final care = context.watch<VehicleCareRepository>();
    final synced = context.select<SyncController, bool>((s) => s.enabled);
    final text = Theme.of(context).textTheme;
    final vehicles = repo.vehicles;
    final reports = history.reports;
    final activeId = repo.active?.id;

    final contents = <Widget>[
      // Both render nothing unless there is something to say.
      const SavedDataNotice(padding: EdgeInsets.only(bottom: Space.l)),
      const CarCheckCard(padding: EdgeInsets.only(bottom: Space.l)),
      if (vehicles.isEmpty)
        _EmptyGarage(onAdd: () => _add(context))
      else
        for (final (i, v) in vehicles.indexed)
          Padding(
            key: ValueKey(v.id),
            padding: EdgeInsets.only(top: i == 0 ? 0 : Space.m),
            child: Reveal(
              index: i,
              offset: const Offset(0, 10),
              child: _VehicleCard(
                vehicle: v,
                active: v.id == activeId,
                reports: history.forVehicle(v.id),
                care: care,
              ),
            ),
          ),
      if (reports.isNotEmpty) ...[
        SectionTitle(
          'Saved reports',
          trailing: reports.length > _maxReports
              ? Text('Latest $_maxReports', style: text.bodySmall)
              : null,
        ),
        Reveal(
          index: vehicles.length,
          offset: const Offset(0, 10),
          child: ReportList(reports: reports.take(_maxReports).toList()),
        ),
      ],
      // Backup covers some of this page and not the rest, so it says which.
      if (synced)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, Space.l, 4, 0),
          child: Text(
            'Vehicles and reports are backed up to your account. Service '
            'history and battery tests stay on this phone.',
            style: text.bodySmall,
          ),
        ),
    ];

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(
          bottom: Space.xl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: TabHeader.margin,
            child: TabHeader(
              title: 'Garage',
              actions: [
                IconButton(
                  tooltip: 'Add vehicle',
                  onPressed: () => _add(context),
                  style: IconButton.styleFrom(foregroundColor: AppColors.body),
                  icon: const Icon(Icons.add_rounded),
                ),
                const AccountButton(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.l,
              Space.screen,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: contents,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyGarage extends StatelessWidget {
  const _EmptyGarage({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add your vehicle', style: text.titleLarge),
          const SizedBox(height: Space.xs),
          Text(
            'Keep its scan reports, service history and reminders in one '
            'place.',
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: Space.l),
          FilledButton(onPressed: onAdd, child: const Text('Add vehicle')),
        ],
      ),
    );
  }
}

/// A vehicle in the garage: who it is, its odometer, what is due next, and
/// its latest report. The whole card opens the vehicle's page.
class _VehicleCard extends StatelessWidget {
  const _VehicleCard({
    required this.vehicle,
    required this.active,
    required this.reports,
    required this.care,
  });
  final Vehicle vehicle;
  final bool active;

  /// This vehicle's saved reports, newest first.
  final List<DiagnosticReport> reports;
  final VehicleCareRepository care;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = care.now;
    final profile = care.profileFor(vehicle.id);
    final next = care.upNext(vehicle.id, limit: 1);
    final hasReminders = care.hasReminders(vehicle.id);
    final latest = reports.isEmpty ? null : reports.first;

    // Odometer fact.
    final km = profile.odometerKm;
    final at = profile.odometerAt;
    final odometer = _Fact(
      label: 'Odometer',
      value: km == null ? null : CareFormat.km(km),
      empty: 'Not added',
      note: km == null || at == null
          ? null
          : profile.source == OdometerSource.readFromCar
          ? 'From your car, ${CareFormat.when(at, now)}'
          : 'Updated ${CareFormat.when(at, now)}',
    );

    // Next reminder fact.
    final due = next.isEmpty ? null : next.first;
    final upNext = _Fact(
      label: 'Next service',
      value: due?.reminder.displayTitle,
      empty: hasReminders ? 'Reminders off' : 'No reminders',
      note: due == null
          ? null
          : [
              // The closest limit says overdue or how soon; an odometer
              // that is missing or old needs saying.
              CareFormat.dueLine(due).split(' · ').first,
              if (due.reason == UnknownReason.needsOdometer ||
                  due.reason == UnknownReason.odometerOutOfDate)
                'check the odometer',
            ].join(', '),
      noteColor: due == null ? null : CareFormat.statusColor(due.status),
    );

    final report = _Fact(
      label: 'Last report',
      value: latest == null ? null : _when(latest.createdAt, now),
      empty: 'None yet',
      note: reports.length > 1 ? '${reports.length} saved' : null,
    );

    final spoken = [
      vehicle.displayName,
      if (vehicle.subtitle.isNotEmpty) vehicle.subtitle,
      if (active) 'Active',
      odometer.spoken,
      upNext.spoken,
      report.spoken,
    ].join('. ');

    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: () => VehicleDetailScreen.open(context, vehicle.id),
      child: MghCard(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.m, Space.m),
        onTap: () => VehicleDetailScreen.open(context, vehicle.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vehicle.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge,
                      ),
                      if (vehicle.subtitle.isNotEmpty)
                        Text(
                          vehicle.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall,
                        ),
                      if (active)
                        const Padding(
                          padding: EdgeInsets.only(top: Space.s),
                          child: Pill('Active', color: AppColors.success),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                const Icon(Icons.chevron_right_rounded, color: AppColors.faint),
              ],
            ),
            const SizedBox(height: Space.m),
            for (final fact in [odometer, upNext, report]) ...[
              const Divider(height: 1),
              fact,
            ],
          ],
        ),
      ),
    );
  }

  static String _when(DateTime at, DateTime now) {
    final w = CareFormat.when(at, now);
    return '${w[0].toUpperCase()}${w.substring(1)}';
  }
}

/// One line of a vehicle's card: the label, then its value and a short note
/// at the end of the line (or under the label when the text is large).
class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    required this.empty,
    this.note,
    this.noteColor,
  });
  final String label;
  final String? value;
  final String empty;
  final String? note;
  final Color? noteColor;

  String get spoken => [label, value ?? empty, ?note].join(', ');

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stacked = MediaQuery.textScalerOf(context).scale(10) >= 13;
    final v = value;
    final name = Text(
      label,
      style: text.bodyMedium?.copyWith(color: AppColors.muted),
    );
    final align = stacked ? TextAlign.start : TextAlign.end;
    final words = Column(
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          v ?? empty,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: text.bodyMedium?.copyWith(
            color: v == null ? AppColors.muted : AppColors.ink,
            fontWeight: v == null ? FontWeight.w400 : FontWeight.w600,
            fontFeatures: AppTheme.tabular,
          ),
        ),
        if (note != null)
          Text(
            note!,
            textAlign: align,
            style: text.bodySmall?.copyWith(color: noteColor),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, Space.xs, 10),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [name, words],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                const SizedBox(width: Space.l),
                Expanded(child: words),
              ],
            ),
    );
  }
}

/// Saved reports as one grouped list. Rows are separated by hairlines,
/// not individual cards.
class ReportList extends StatelessWidget {
  const ReportList({super.key, required this.reports, this.showVehicle = true});
  final List<DiagnosticReport> reports;

  /// Name the vehicle on each row. Turn off where the vehicle is already
  /// obvious (its own page).
  final bool showVehicle;

  @override
  Widget build(BuildContext context) {
    return MghCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, r) in reports.indexed) ...[
            if (i > 0)
              const Divider(height: 1, indent: Space.l, endIndent: Space.l),
            ReportTile(
              key: ValueKey(r.id),
              report: r,
              showVehicle: showVehicle,
            ),
          ],
        ],
      ),
    );
  }
}

/// One saved report: when, which vehicle, how many codes. A flat row that
/// opens the report. Group several in a [ReportList].
class ReportTile extends StatelessWidget {
  const ReportTile({super.key, required this.report, this.showVehicle = true});
  final DiagnosticReport report;
  final bool showVehicle;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final text = Theme.of(context).textTheme;
    final when = DateFormat('d MMM yyyy, h:mm\u00a0a').format(r.createdAt);
    // "No codes" only when the scan actually read them. A scan the vehicle
    // did not answer is "Codes not read", never a clean bill of health.
    final codes = switch (r.knownCodeCount) {
      null => 'Codes not read',
      0 => 'No codes',
      1 => '1 code',
      final n => '$n codes',
    };
    final title = showVehicle ? r.vehicleName : when;
    final meta = showVehicle ? when : null;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          ReportScreen.openSaved(context, r);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.l,
            vertical: Space.m,
          ),
          child: Row(
            children: [
              _StatusDot(
                color: r.codeCount > 0
                    ? AppColors.caution
                    : r.faultScan == FaultScanState.complete
                    ? AppColors.success
                    : AppColors.muted,
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium,
                    ),
                    if (meta != null) Text(meta, style: text.bodySmall),
                    Text(codes, style: text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Space.s),
              const Icon(Icons.chevron_right_rounded, color: AppColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// A flat status marker. The wording beside it carries the meaning, so the
/// colour is never the only signal.
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
