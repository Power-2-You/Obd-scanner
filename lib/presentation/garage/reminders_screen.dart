import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/design_system.dart';
import 'reminder_setup_sheet.dart';
import 'reminder_sheet.dart';
import 'reminder_tile.dart';

/// Every reminder for one vehicle, most pressing first: switch each on or
/// off, open one to change when it is due or how often it repeats, add more.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key, required this.vehicleId});
  final String vehicleId;

  static Future<void> open(BuildContext context, String vehicleId) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RemindersScreen(vehicleId: vehicleId),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final vehicle = context.watch<VehicleRepository>().byId(vehicleId);
    final care = context.watch<VehicleCareRepository>();
    if (vehicle == null) return const Scaffold(body: SizedBox.shrink());
    final odometerAt = care.profileFor(vehicleId).odometerAt;
    final on = care.upNext(vehicleId);
    final off = [
      for (final r in care.remindersFor(vehicleId))
        if (!r.enabled) care.statusOf(r),
    ];
    final all = [...on, ...off];
    final taken = {for (final d in all) d.reminder.type};
    final moreTypical = ServiceType.values.any(
      (t) => t.hasTypicalInterval && !taken.contains(t),
    );

    void setUp() => ReminderSetupSheet.open(context, vehicleId: vehicleId);

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xxl,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                vehicle.displayName,
                style: text.bodyMedium?.copyWith(color: BrandColors.muted),
              ),
            ),
            const SizedBox(height: Space.l),
            if (all.isEmpty)
              EmptyState(
                icon: Icons.event_repeat_rounded,
                title: 'No reminders yet',
                message:
                    'Pick what you’d like to keep track of – oil changes, '
                    'tyre pressures, rego and more.',
                action: FilledButton(
                  onPressed: setUp,
                  child: const Text('Set up reminders'),
                ),
              )
            else ...[
              MghCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, d) in all.indexed) ...[
                      if (i > 0)
                        const Divider(
                          height: 1,
                          indent: Space.l,
                          endIndent: Space.l,
                        ),
                      ReminderTile(
                        key: ValueKey(d.reminder.id),
                        due: d,
                        odometerAt: odometerAt,
                        onTap: () => ReminderSheet.open(
                          context,
                          vehicleId: vehicleId,
                          reminder: d.reminder,
                        ),
                        trailing: _EnabledSwitch(reminder: d.reminder),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                onPressed: () =>
                    ReminderSheet.open(context, vehicleId: vehicleId),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add reminder'),
              ),
              if (moreTypical) ...[
                const SizedBox(height: Space.s),
                TextButton(
                  onPressed: setUp,
                  style: TextButton.styleFrom(minimumSize: const Size(44, 48)),
                  child: const Text('Add typical reminders'),
                ),
              ],
            ],
            const SizedBox(height: Space.xl),
            const InfoNote(
              icon: Icons.notifications_off_outlined,
              text:
                  'Reminders show in the app – on your dashboard and this '
                  'vehicle’s page. You won’t get phone notifications.',
            ),
            const SizedBox(height: Space.s),
            const InfoNote(
              icon: Icons.lock_outline_rounded,
              text: 'Stored on this phone only.',
            ),
          ],
        ),
      ),
    );
  }
}

class _EnabledSwitch extends StatelessWidget {
  const _EnabledSwitch({required this.reminder});
  final Reminder reminder;

  @override
  Widget build(BuildContext context) {
    final care = context.read<VehicleCareRepository>();
    return Semantics(
      label: 'Remind me about ${reminder.displayTitle}',
      child: Switch(
        value: reminder.enabled,
        onChanged: (v) {
          Haptics.select();
          care.setReminderEnabled(reminder.id, v).catchError((Object _) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Could not save on this phone. Please try again.',
                ),
              ),
            );
          });
        },
      ),
    );
  }
}
