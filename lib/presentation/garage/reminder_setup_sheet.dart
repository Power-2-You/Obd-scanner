import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_fields.dart';
import 'care_format.dart';
import 'reminder_tile.dart';

/// Picks which reminders a vehicle gets, each with its typical interval.
/// Ones the vehicle already has are not offered again.
class ReminderSetupSheet extends StatefulWidget {
  const ReminderSetupSheet({super.key, required this.vehicleId});
  final String vehicleId;

  /// Suggested to begin with.
  static const starters = {
    ServiceType.oilAndFilter,
    ServiceType.tyrePressure,
    ServiceType.registration,
  };

  static Future<void> open(
    BuildContext context, {
    required String vehicleId,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = await showCareSheet<String>(
      context,
      (_) => ReminderSetupSheet(vehicleId: vehicleId),
    );
    if (message != null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  State<ReminderSetupSheet> createState() => _ReminderSetupSheetState();
}

class _ReminderSetupSheetState extends State<ReminderSetupSheet> {
  late final List<ServiceType> _options;
  late final Set<ServiceType> _picked;
  bool _saving = false;
  bool _failed = false;
  bool _nonePicked = false;

  @override
  void initState() {
    super.initState();
    final care = context.read<VehicleCareRepository>();
    final taken = {for (final r in care.remindersFor(widget.vehicleId)) r.type};
    _options = [
      for (final t in ServiceType.values)
        if (t.hasTypicalInterval && !taken.contains(t)) t,
    ];
    _picked = {
      for (final t in ReminderSetupSheet.starters)
        if (_options.contains(t)) t,
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_picked.isEmpty) {
      Haptics.warn();
      setState(() => _nonePicked = true);
      return;
    }
    final care = context.read<VehicleCareRepository>();
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      // In the order they are listed.
      final added = await care.addTypicalReminders(
        widget.vehicleId,
        _options.where(_picked.contains),
      );
      Haptics.success();
      final unscheduled = added.where((r) => !r.isScheduled).length;
      nav.pop(
        unscheduled == 0
            ? 'Reminders added.'
            : 'Reminders added. Set when each is next due, or log the last '
                  'service.',
      );
    } catch (_) {
      Haptics.warn();
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _picked.length;
    return CareSheetBody(
      title: 'Service reminders',
      intro:
          'Pick what you’d like to keep track of. Then set when each is next '
          'due, or log the last service and the next one is worked out for '
          'you.',
      children: [
        for (final t in _options)
          CheckboxListTile(
            value: _picked.contains(t),
            onChanged: (v) => setState(() {
              _nonePicked = false;
              if (v == true) {
                _picked.add(t);
              } else {
                _picked.remove(t);
              }
            }),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: Space.screen,
            ),
            secondary: ServiceBadge(type: t, size: 36),
            title: Text(t.label),
            subtitle: Text(CareFormat.typicalInterval(t) ?? ''),
          ),
        Padding(
          padding: CareSheetBody.inset.copyWith(top: Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Typical intervals – check your owner’s manual, or for rego '
                'and insurance your renewal notice. You can change any of '
                'them later.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.xl),
              FilledButton(
                onPressed: _save,
                child: Text(
                  n == 0
                      ? 'Add reminders'
                      : 'Add $n reminder${n == 1 ? '' : 's'}',
                ),
              ),
              if (_nonePicked)
                const Padding(
                  padding: EdgeInsets.only(top: Space.m),
                  child: InfoNote(
                    live: true,
                    text: 'Pick at least one reminder to add.',
                  ),
                ),
              if (_failed) const SaveError(),
              const SizedBox(height: Space.l),
              const InfoNote(
                icon: Icons.notifications_off_outlined,
                text:
                    'Reminders show in the app – on your dashboard and this '
                    'vehicle’s page. You won’t get phone notifications.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
