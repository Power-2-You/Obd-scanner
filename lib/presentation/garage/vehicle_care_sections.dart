import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';
import 'log_service_sheet.dart';
import 'odometer_sheet.dart';
import 'reminder_setup_sheet.dart';
import 'reminder_sheet.dart';
import 'reminder_tile.dart';
import 'reminders_screen.dart';
import 'service_timeline.dart';
import 'tyre_pressure_sheet.dart';

/// The top of a vehicle's page: its name, the odometer (the number that
/// leads), and the page's one gold action, "Log a service".
class VehicleHeaderCard extends StatelessWidget {
  const VehicleHeaderCard({
    super.key,
    required this.vehicle,
    required this.active,
    required this.onUse,
  });

  final Vehicle vehicle;
  final bool active;

  /// Makes this the vehicle used for diagnostics.
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // At large text the pill drops under the name instead of squeezing it.
    final pillBelow = MediaQuery.textScalerOf(context).scale(10) > 13;
    const pill = Pill('Active', color: BrandColors.yellow);
    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        vehicle.displayName,
                        style: text.headlineSmall,
                      ),
                    ),
                    if (vehicle.subtitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.xs),
                        child: Text(
                          vehicle.subtitle,
                          style: text.bodyMedium?.copyWith(
                            color: BrandColors.muted,
                          ),
                        ),
                      ),
                    if (active && pillBelow)
                      const Padding(
                        padding: EdgeInsets.only(top: Space.s),
                        child: pill,
                      ),
                  ],
                ),
              ),
              if (active && !pillBelow) ...[
                const SizedBox(width: Space.s),
                pill,
              ],
            ],
          ),
          const SizedBox(height: Space.l),
          OdometerReadout(vehicleId: vehicle.id),
          const SizedBox(height: Space.l),
          FilledButton.icon(
            onPressed: () => LogServiceSheet.open(
              context,
              vehicleId: vehicle.id,
              vehicleName: vehicle.displayName,
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Log a service'),
          ),
          const SizedBox(height: Space.m),
          if (active)
            Text(
              // Without the AI proxy the tab is the built-in mechanic guide.
              AppConfig.aiConfigured
                  ? 'Used for reports, battery tests and AI mechanic '
                        'questions.'
                  : 'Used for reports, battery tests and the mechanic guide.',
              textAlign: TextAlign.center,
              style: text.bodySmall,
            )
          else
            OutlinedButton(
              onPressed: onUse,
              child: const Text('Use for diagnostics'),
            ),
        ],
      ),
    );
  }
}

/// The odometer on a raised panel: the reading, where it came from and how
/// old it is. Tapping it opens [OdometerSheet].
class OdometerReadout extends StatelessWidget {
  const OdometerReadout({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final care = context.watch<VehicleCareRepository>();
    final p = care.profileFor(vehicleId);
    final km = p.odometerKm;
    final at = p.odometerAt;
    final now = care.now;
    final fromCar = p.source == OdometerSource.readFromCar;
    final old = at != null && now.difference(at) > CareRules.odometerCurrentFor;
    // At large text the badges become plain words, which can wrap.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final badge = km != null && fromCar && !large;
    final String meta;
    if (km == null || at == null) {
      meta = 'Add it to keep distance reminders right.';
    } else if (fromCar) {
      final when = CareFormat.when(at, now);
      meta = large
          ? 'Read from your car $when'
          : '${when[0].toUpperCase()}${when.substring(1)}';
    } else {
      meta = 'Updated ${CareFormat.when(at, now)}';
    }
    final spoken = km == null
        ? 'Odometer, not added. $meta'
        : 'Odometer, ${CareFormat.km(km)}. '
              '${fromCar ? 'Read from your car' : 'Entered by you'}, '
              '${CareFormat.when(at!, now)}'
              '${old ? '. May be out of date' : ''}';

    final r = BorderRadius.circular(Radii.control);
    return Semantics(
      button: true,
      label: spoken,
      hint: km == null ? 'Add the odometer' : 'Update the odometer',
      excludeSemantics: true,
      onTap: () => OdometerSheet.open(context, vehicleId),
      child: Pressable(
        onTap: () => OdometerSheet.open(context, vehicleId),
        borderRadius: r,
        child: MghCard(
          tone: CardTone.raised,
          radius: Radii.control,
          padding: const EdgeInsets.fromLTRB(
            Space.l,
            Space.m,
            Space.m,
            Space.m,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Odometer', style: text.labelMedium),
                    const SizedBox(height: Space.xs),
                    if (km == null)
                      Text(
                        'Not added',
                        style: text.titleLarge?.copyWith(
                          color: BrandColors.muted,
                        ),
                      )
                    else
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: CareFormat.whole(km.floor()),
                                style: text.numeral(30),
                              ),
                              TextSpan(text: ' km', style: text.unit(15)),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: Space.s),
                    Wrap(
                      spacing: Space.s,
                      runSpacing: Space.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (badge)
                          const Pill(
                            'Read from your car',
                            icon: Icons.sensors_rounded,
                          ),
                        Text(meta, style: text.bodySmall),
                        if (old && !large)
                          const Pill(
                            'May be out of date',
                            color: BrandColors.caution,
                          )
                        else if (old)
                          Text(
                            'May be out of date',
                            style: text.bodySmall?.copyWith(
                              color: BrandColors.caution,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.s),
              Icon(
                km == null ? Icons.add_rounded : Icons.edit_outlined,
                size: 20,
                color: BrandColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The vehicle's most pressing reminders (up to [limit]), or a calm way to
/// set them up.
class UpNextSection extends StatelessWidget {
  const UpNextSection({super.key, required this.vehicle, this.limit = 3});
  final Vehicle vehicle;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final care = context.watch<VehicleCareRepository>();
    final has = care.hasReminders(vehicle.id);
    final due = care.upNext(vehicle.id);
    final odometerAt = care.profileFor(vehicle.id).odometerAt;

    final Widget body;
    if (!has) {
      body = MghCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _IconWell(Icons.event_repeat_rounded),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Set up service reminders', style: text.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Oil changes, tyre pressures, rego and more – with '
                        'what’s due next always here.',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.l),
            OutlinedButton(
              onPressed: () =>
                  ReminderSetupSheet.open(context, vehicleId: vehicle.id),
              child: const Text('Set up reminders'),
            ),
          ],
        ),
      );
    } else if (due.isEmpty) {
      body = MghCard(
        child: Text('All reminders are off.', style: text.bodyMedium),
      );
    } else {
      final shown = due.take(limit).toList();
      body = MghCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, d) in shown.indexed) ...[
              if (i > 0)
                const Divider(height: 1, indent: Space.l, endIndent: Space.l),
              ReminderTile(
                key: ValueKey(d.reminder.id),
                due: d,
                odometerAt: odometerAt,
                onTap: () => ReminderSheet.open(
                  context,
                  vehicleId: vehicle.id,
                  reminder: d.reminder,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Up next',
          actionLabel: has ? 'All reminders' : null,
          onAction: has
              ? () => RemindersScreen.open(context, vehicle.id)
              : null,
        ),
        body,
      ],
    );
  }
}

/// The placard's recommended pressures in psi and kPa, when they were last
/// checked, and a pointer to the IQ's inflator.
class TyrePressureSection extends StatelessWidget {
  const TyrePressureSection({super.key, required this.vehicle});
  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final care = context.watch<VehicleCareRepository>();
    final p = care.profileFor(vehicle.id);
    final last = care.lastRecordOf(vehicle.id, ServiceType.tyrePressure);
    void edit() => TyrePressureSheet.open(context, vehicle.id);
    void logCheck() => LogServiceSheet.open(
      context,
      vehicleId: vehicle.id,
      vehicleName: vehicle.displayName,
      type: ServiceType.tyrePressure,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Tyre pressures',
          actionLabel: p.hasTyrePressures ? 'Edit' : null,
          onAction: p.hasTyrePressures ? edit : null,
        ),
        MghCard(
          child: p.hasTyrePressures
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _Pressure(label: 'Front', psi: p.tyreFrontPsi),
                        ),
                        const SizedBox(width: Space.l),
                        Expanded(
                          child: _Pressure(label: 'Rear', psi: p.tyreRearPsi),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.m),
                    Text(
                      'Recommended cold pressures, from the placard on the '
                      'driver’s door jamb.',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: Space.l),
                    const InfoNote(
                      icon: Icons.tire_repair_rounded,
                      text:
                          'Your IQ can inflate to these. Check the tyres '
                          'cold – before you’ve driven far.',
                    ),
                    const Divider(height: Space.xl),
                    // One line normally; the action wraps under at large
                    // text.
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          last == null
                              ? 'No check logged yet'
                              : 'Last checked '
                                    '${CareFormat.when(last.date, care.now)}',
                          style: text.bodyMedium,
                        ),
                        TextButton(
                          onPressed: logCheck,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                          ),
                          child: const Text('Log a check'),
                        ),
                      ],
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _IconWell(Icons.tire_repair_rounded),
                        const SizedBox(width: Space.m),
                        Expanded(
                          child: Text(
                            'Add the pressures from the placard inside the '
                            'driver’s door, so they’re here when you top up '
                            'with your IQ.',
                            style: text.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.l),
                    OutlinedButton(
                      onPressed: edit,
                      child: const Text('Add pressures'),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Pressure extends StatelessWidget {
  const _Pressure({required this.label, required this.psi});
  final String label;
  final double? psi;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = psi;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: v == null
          ? '$label tyres, not added'
          : '$label tyres, ${CareFormat.psi(v)}, ${CareFormat.kpa(v)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium),
          const SizedBox(height: Space.xs),
          if (v == null)
            Text(
              'Not added',
              style: text.titleMedium?.copyWith(color: BrandColors.muted),
            )
          else ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: formatReading(v, v == v.roundToDouble() ? 0 : 1),
                      style: text.numeral(28),
                    ),
                    TextSpan(text: ' psi', style: text.unit(14)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(CareFormat.kpa(v), style: text.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Logged services as a timeline (the latest [preview] until expanded),
/// with what has been spent, and where it is kept.
class ServiceHistorySection extends StatefulWidget {
  const ServiceHistorySection({
    super.key,
    required this.vehicle,
    this.preview = 5,
  });
  final Vehicle vehicle;
  final int preview;

  @override
  State<ServiceHistorySection> createState() => _ServiceHistorySectionState();
}

class _ServiceHistorySectionState extends State<ServiceHistorySection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final care = context.watch<VehicleCareRepository>();
    final v = widget.vehicle;
    final records = care.recordsFor(v.id);
    final spent = care.totalCost(v.id);
    final shown = _all || records.length <= widget.preview
        ? records
        : records.take(widget.preview).toList();
    void log() => LogServiceSheet.open(
      context,
      vehicleId: v.id,
      vehicleName: v.displayName,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Service history',
          count: records.isEmpty ? null : records.length,
          // Short, so the heading keeps its room at large text.
          actionLabel: 'Add',
          onAction: log,
        ),
        if (records.isEmpty)
          MghCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _IconWell(Icons.history_rounded),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('No services logged yet', style: text.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text(
                        'Log your last service and when the next one is due '
                        'is worked out for you.',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (spent != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.m),
              child: Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                children: [
                  StatChip(
                    value: CareFormat.money(spent),
                    label: 'Logged costs',
                    icon: Icons.payments_outlined,
                  ),
                  StatChip(
                    value: CareFormat.monthYear(records.last.date),
                    label: 'Logged since',
                    icon: Icons.event_outlined,
                  ),
                ],
              ),
            ),
          ServiceTimeline(
            records: shown,
            onOpen: (r) => LogServiceSheet.open(
              context,
              vehicleId: v.id,
              vehicleName: v.displayName,
              record: r,
            ),
          ),
          if (shown.length < records.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _all = true),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: Text('Show all ${records.length}'),
              ),
            ),
        ],
        const SizedBox(height: Space.m),
        const InfoNote(
          icon: Icons.lock_outline_rounded,
          text:
              'Service history, reminders and tyre pressures are stored on '
              'this phone only.',
        ),
      ],
    );
  }
}

/// A quiet round icon well that leads a prompt.
class _IconWell extends StatelessWidget {
  const _IconWell(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 40,
      height: 40,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: Surfaces.raised,
      ),
      child: Icon(icon, size: 20, color: BrandColors.lightGrey),
    ),
  );
}
