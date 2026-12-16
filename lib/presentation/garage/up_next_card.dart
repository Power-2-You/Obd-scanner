import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/design_system.dart';
import 'garage_notices.dart';
import 'reminder_setup_sheet.dart';
import 'reminder_sheet.dart';
import 'reminder_tile.dart';
import 'vehicle_detail_screen.dart';

/// Dashboard card with the active vehicle's most pressing service reminders.
/// Renders nothing when there is nothing to show.
///
/// It brings its own "Up next" heading and the section gap above it, so it
/// can sit in a list as is (`const UpNextCard()`). With reminders: up to
/// [maxItems], most pressing first. Without any: one calm "Set up service
/// reminders" prompt, until it is put away. Above them, while a real scanner
/// is plugged into a car that may not be this vehicle, the [CarCheckCard]
/// question. It listens only to the garage and its care records, never to
/// live data.
class UpNextCard extends StatelessWidget {
  const UpNextCard({super.key, this.header = true});

  /// Draw the "Up next" section heading (and its gap) above the card.
  final bool header;

  static const maxItems = 3;

  @override
  Widget build(BuildContext context) {
    // Optional, so a screen tested without the garage still builds.
    final vehicle = Provider.of<VehicleRepository?>(context)?.active;
    final care = Provider.of<VehicleCareRepository?>(context);
    if (vehicle == null || care == null || !care.loaded) {
      return const SizedBox.shrink();
    }
    final reminders = _reminders(context, vehicle, care);
    // While a real scanner is in a car that may not be this vehicle, that
    // question comes first: until it is answered, the odometer – and so the
    // distance reminders – are not updated from the car.
    if (care.carCheck?.vehicleId != vehicle.id) return reminders;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CarCheckCard(
          vehicleId: vehicle.id,
          // The "Up next" heading brings its own gap.
          padding: EdgeInsets.only(bottom: header ? 0 : Space.m),
        ),
        reminders,
      ],
    );
  }

  Widget _reminders(
    BuildContext context,
    Vehicle vehicle,
    VehicleCareRepository care,
  ) {
    if (!care.hasReminders(vehicle.id)) {
      if (care.isSetupPromptDismissed(vehicle.id)) {
        return const SizedBox.shrink();
      }
      return _Section(
        header: header,
        child: _SetupPrompt(vehicle: vehicle, care: care),
      );
    }

    final due = care.upNext(vehicle.id, limit: maxItems);
    if (due.isEmpty) return const SizedBox.shrink(); // all switched off
    final odometerAt = care.profileFor(vehicle.id).odometerAt;
    return _Section(
      header: header,
      onSeeAll: () => VehicleDetailScreen.open(context, vehicle.id),
      child: MghCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, d) in due.indexed) ...[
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
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.header, required this.child, this.onSeeAll});
  final bool header;
  final Widget child;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    if (!header) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Up next',
          icon: Icons.event_repeat_rounded,
          actionLabel: onSeeAll == null ? null : 'See all',
          onAction: onSeeAll,
        ),
        child,
      ],
    );
  }
}

/// "Set up service reminders" for a vehicle with none. "Not now" puts it
/// away for good (the vehicle page still offers it).
class _SetupPrompt extends StatelessWidget {
  const _SetupPrompt({required this.vehicle, required this.care});
  final Vehicle vehicle;
  final VehicleCareRepository care;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: Surfaces.raised,
                  ),
                  child: const Icon(
                    Icons.event_repeat_rounded,
                    size: 20,
                    color: BrandColors.lightGrey,
                  ),
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Set up service reminders', style: text.titleMedium),
                    const SizedBox(height: Space.xs),
                    Text(
                      'Keep oil changes, tyre pressures and rego on track '
                      'for ${vehicle.displayName}.',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.s,
            children: [
              TextButton(
                onPressed: () {
                  Haptics.tap();
                  care.dismissSetupPrompt(vehicle.id).catchError((Object _) {});
                },
                style: TextButton.styleFrom(
                  foregroundColor: BrandColors.muted,
                  minimumSize: const Size(44, 44),
                ),
                child: const Text('Not now'),
              ),
              TextButton(
                onPressed: () =>
                    ReminderSetupSheet.open(context, vehicleId: vehicle.id),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: const Text('Set up'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
