import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../cloud/sync_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../dtc/dtc.dart';
import '../../history/diagnostic_report.dart';
import '../../history/history_repository.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../account/account_screen.dart';
import '../customer/profile_nudge.dart';
import '../motion/reveal.dart';
import '../report/report_screen.dart';
import '../widgets/brand.dart';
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
      // After the vehicles, not before: the garage is the point of this
      // screen, and a question card must not push it down or compete with
      // "Add vehicle" as the main action.
      const Padding(
        padding: EdgeInsets.only(top: Space.l),
        child: ProfileNudgeCard(),
      ),
      if (reports.isNotEmpty) ...[
        SectionTitle(
          'Recent reports',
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
    ];

    return SafeArea(
      bottom: false,
      child: ListView(
        // With the glass tab bar over the content, the Scaffold reports the
        // bar's height as bottom padding.
        padding: EdgeInsets.only(
          bottom: Space.xl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: TabHeader.margin,
            child: TabHeader(
              title: 'Garage',
              subtitle: synced
                  ? 'Vehicles and reports are backed up to your account. '
                        'Service history and battery tests stay on this phone.'
                  : 'Your vehicles, service history and reports, stored on '
                        'this phone.',
              actions: [
                IconButton(
                  tooltip: 'Add vehicle',
                  onPressed: () => _add(context),
                  style: IconButton.styleFrom(
                    foregroundColor: BrandColors.lightGrey,
                  ),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xxl, Space.l, Space.xl),
      child: Column(
        children: [
          const ExcludeSemantics(
            child: Opacity(
              opacity: 0.3,
              child: MghMark(size: 72, tone: LogoTone.white),
            ),
          ),
          const SizedBox(height: Space.xl),
          Text(
            'Add your first vehicle',
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
          const SizedBox(height: Space.s),
          Text(
            // Without the AI proxy the tab is the built-in mechanic guide.
            AppConfig.aiConfigured
                ? 'Save its make, model and engine so reports and AI '
                      'mechanic answers are about your car.'
                : 'Save its make, model and engine so reports and the '
                      'mechanic guide are about your car.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
          const SizedBox(height: Space.xl),
          SizedBox(
            width: 220,
            child: FilledButton(
              onPressed: onAdd,
              child: const Text('Add vehicle'),
            ),
          ),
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
    final reportLine = latest == null
        ? 'No reports yet'
        : 'Last report ${CareFormat.when(latest.createdAt, now)} · '
              '${reports.length} report${reports.length == 1 ? '' : 's'}';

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
      label: 'Up next',
      value: due?.reminder.displayTitle,
      empty: hasReminders ? 'Reminders off' : 'No reminders',
      note: due == null
          ? (hasReminders ? null : 'Open to set them up')
          : [
              // The closest limit says overdue or how soon; an odometer
              // that is missing or old needs saying.
              if (due.reason == UnknownReason.needsOdometer ||
                  due.reason == UnknownReason.odometerOutOfDate)
                'Check odometer',
              CareFormat.dueLine(due).split(' · ').first,
            ].join(' · '),
      noteColor: due == null ? null : CareFormat.statusColor(due.status),
    );

    final spoken = [
      vehicle.displayName,
      if (vehicle.subtitle.isNotEmpty) vehicle.subtitle,
      if (active) 'Active',
      odometer.spoken,
      upNext.spoken,
      reportLine,
    ].join('. ');

    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: () => VehicleDetailScreen.open(context, vehicle.id),
      child: MghCard(
        padding: const EdgeInsets.all(Space.l),
        onTap: () => VehicleDetailScreen.open(context, vehicle.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? BrandColors.yellowSoft
                        : BrandColors.surfaceHigh,
                  ),
                  child: Icon(
                    Icons.directions_car_filled_rounded,
                    size: 22,
                    color: active ? BrandColors.yellow : BrandColors.muted,
                  ),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vehicle.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium,
                      ),
                      if (vehicle.subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            vehicle.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: BrandColors.faint,
                ),
              ],
            ),
            const SizedBox(height: Space.l),
            _Facts(first: odometer, second: upNext),
            const SizedBox(height: Space.m),
            Wrap(
              spacing: Space.s,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (active) const Pill('Active', color: BrandColors.yellow),
                Text(reportLine, style: text.bodySmall),
                if (latest?.isSimulated ?? false) const Pill('Simulated'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Two facts on one raised panel: side by side, or stacked when the text is
/// large.
class _Facts extends StatelessWidget {
  const _Facts({required this.first, required this.second});
  final _Fact first;
  final _Fact second;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    return MghCard(
      tone: CardTone.raised,
      radius: Radii.control,
      padding: const EdgeInsets.all(Space.m),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                first,
                const Divider(height: Space.xl),
                second,
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: first),
                  const VerticalDivider(width: Space.xl),
                  Expanded(child: second),
                ],
              ),
            ),
    );
  }
}

/// A label, a value and a short note; "Not added" style text when there is
/// no value.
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
    final v = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelMedium),
        const SizedBox(height: Space.xs),
        Text(
          v ?? empty,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: v == null
              ? text.titleSmall?.copyWith(color: BrandColors.muted)
              : text.titleSmall?.copyWith(
                  color: BrandColors.white,
                  fontFeatures: AppTheme.tabular,
                ),
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note!, style: text.bodySmall?.copyWith(color: noteColor)),
        ],
      ],
    );
  }
}

/// Saved reports as one calm, grouped list. Rows are separated by hairlines,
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
    final meta = showVehicle ? '$when · $codes' : codes;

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
                    ? BrandColors.caution
                    : r.faultScan == FaultScanState.complete
                    ? BrandColors.success
                    : BrandColors.muted,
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
                    const SizedBox(height: Space.xs),
                    Wrap(
                      spacing: Space.s,
                      runSpacing: Space.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(meta, style: text.bodySmall),
                        if (r.isSimulated) const Pill('Simulated'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.s),
              const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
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
