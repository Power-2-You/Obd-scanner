import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_fields.dart';
import 'care_format.dart';

/// Adds a reminder, or edits one: when it is next due (date and/or
/// odometer, whichever comes first), how often it repeats, on or off.
class ReminderSheet extends StatefulWidget {
  const ReminderSheet({
    super.key,
    required this.vehicleId,
    this.reminder,
    this.type,
  });

  final String vehicleId;

  /// The reminder being edited; null adds one.
  final Reminder? reminder;

  /// Preselected type for a new reminder.
  final ServiceType? type;

  static Future<void> open(
    BuildContext context, {
    required String vehicleId,
    Reminder? reminder,
    ServiceType? type,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = await showCareSheet<String>(
      context,
      (_) =>
          ReminderSheet(vehicleId: vehicleId, reminder: reminder, type: type),
    );
    if (message != null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<ReminderSheet> {
  final _form = GlobalKey<FormState>();
  late ServiceType _type;
  DateTime? _dueDate;
  late bool _enabled;
  late final TextEditingController _title;
  late final TextEditingController _dueKm;
  late final TextEditingController _months;
  late final TextEditingController _everyKm;
  bool _saving = false;
  bool _failed = false;

  bool get _editing => widget.reminder != null;

  @override
  void initState() {
    super.initState();
    final r = widget.reminder;
    _type = r?.type ?? widget.type ?? _firstFreeType();
    _dueDate = r?.dueDate;
    _enabled = r?.enabled ?? true;
    _title = TextEditingController(text: r?.title);
    _dueKm = TextEditingController(
      text: r?.dueOdometerKm == null
          ? null
          : CareFormat.whole(r!.dueOdometerKm!),
    );
    _months = TextEditingController(
      text: _whole(r == null ? _type.typicalMonths : r.repeatMonths),
    );
    _everyKm = TextEditingController(
      text: _whole(r == null ? _type.typicalKm : r.repeatKm),
    );
  }

  static String _whole(int? v) => v == null ? '' : CareFormat.whole(v);

  /// The first type this vehicle has no reminder for yet.
  ServiceType _firstFreeType() {
    final options = _typeOptions(context.read<VehicleCareRepository>());
    return options.isEmpty ? ServiceType.other : options.first;
  }

  /// Types a new reminder can be for: one of each, any number of "other".
  List<ServiceType> _typeOptions(VehicleCareRepository care) {
    final taken = {for (final r in care.remindersFor(widget.vehicleId)) r.type};
    return [
      for (final t in ServiceType.values)
        if (t == ServiceType.other || !taken.contains(t)) t,
    ];
  }

  @override
  void dispose() {
    for (final c in [_title, _dueKm, _months, _everyKm]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changeType(ServiceType t) {
    setState(() {
      _type = t;
      // A new reminder starts from the new type's typical interval.
      _months.text = _whole(t.typicalMonths);
      _everyKm.text = _whole(t.typicalKm);
    });
  }

  String? _kmError(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final km = CareFormat.parse(v);
    if (km == null || km <= 0 || km > CareRules.maxOdometerKm) {
      return 'Enter an odometer reading in kilometres';
    }
    return null;
  }

  String? _monthsError(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final m = CareFormat.parse(v);
    if (m == null || m < 1 || m > 120 || m != m.roundToDouble()) {
      return 'Enter whole months, from 1 to 120';
    }
    return null;
  }

  String? _everyKmError(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final km = CareFormat.parse(v);
    if (km == null || km < 100 || km > 500000) {
      return 'Enter kilometres, from 100 to 500,000';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) {
      Haptics.warn();
      return;
    }
    final care = context.read<VehicleCareRepository>();
    final nav = Navigator.of(context);
    final dueKm = CareFormat.parse(_dueKm.text);
    final months = CareFormat.parse(_months.text)?.round();
    final everyKm = CareFormat.parse(_everyKm.text)?.round();
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final existing = widget.reminder;
      final Reminder saved;
      if (existing == null) {
        saved = await care.addReminder(
          vehicleId: widget.vehicleId,
          type: _type,
          dueDate: _dueDate,
          dueOdometerKm: dueKm,
          repeatMonths: months,
          repeatKm: everyKm,
          title: _title.text,
        );
      } else {
        saved = existing.copyWith(
          dueDate: _dueDate,
          clearDueDate: _dueDate == null,
          dueOdometerKm: dueKm,
          clearDueOdometer: dueKm == null,
          repeatMonths: months,
          clearRepeatMonths: months == null,
          repeatKm: everyKm,
          clearRepeatKm: everyKm == null,
          enabled: _enabled,
          title: _type == ServiceType.other ? _title.text.trim() : null,
        );
        await care.updateReminder(saved);
      }
      Haptics.success();
      final line = CareFormat.dueLine(care.statusOf(saved));
      nav.pop(
        saved.isScheduled
            ? 'Reminder saved. ${saved.displayTitle}: '
                  '${line[0].toLowerCase()}${line.substring(1)}.'
            : 'Reminder saved.',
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

  Future<void> _delete() async {
    final care = context.read<VehicleCareRepository>();
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this reminder?'),
        content: const Text('Your service history stays as it is.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await care.deleteReminder(widget.reminder!.id);
      nav.pop('Reminder deleted.');
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final care = context.watch<VehicleCareRepository>();
    final now = care.now;
    final odometer = care.profileFor(widget.vehicleId).odometerKm;
    final existing = widget.reminder;
    final last = existing == null ? null : care.lastServiceFor(existing);
    final title = existing?.displayTitle ?? 'New reminder';

    Widget field(Widget child) => Padding(
      padding: CareSheetBody.inset.copyWith(bottom: Space.l),
      child: child,
    );

    return Form(
      key: _form,
      child: CareSheetBody(
        title: title,
        intro: existing == null
            ? null
            : last == null
            ? null
            : 'Last done ${CareFormat.date(last.date)}'
                  '${last.odometerKm == null ? '' : ' at ${CareFormat.km(last.odometerKm!)}'}.',
        children: [
          if (!_editing)
            field(
              ServiceTypeField(
                value: _type,
                options: _typeOptions(care),
                onChanged: _changeType,
              ),
            ),
          if (_type == ServiceType.other)
            field(
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                decoration: const InputDecoration(
                  labelText: 'What it’s for',
                  hintText: 'e.g. Timing belt',
                ),
              ),
            ),
          const SheetLabel('Next due – whichever comes first'),
          field(
            CareDateField(
              label: 'Date',
              value: _dueDate,
              clearable: true,
              firstDate: DateTime(now.year - 5),
              lastDate: DateTime(now.year + 10, 12, 31),
              onChanged: (d) => setState(() => _dueDate = d),
            ),
          ),
          field(
            CareNumberField(
              controller: _dueKm,
              label: 'Odometer',
              unit: 'km',
              helper: odometer == null
                  ? null
                  : 'Your odometer: ${CareFormat.km(odometer)}',
              validator: _kmError,
            ),
          ),
          const SheetLabel('Then every'),
          Padding(
            padding: CareSheetBody.inset.copyWith(bottom: Space.s),
            child: _Pair(
              first: CareNumberField(
                controller: _months,
                label: 'Months',
                validator: _monthsError,
              ),
              second: CareNumberField(
                controller: _everyKm,
                label: 'Kilometres',
                validator: _everyKmError,
              ),
            ),
          ),
          Padding(
            padding: CareSheetBody.inset.copyWith(bottom: Space.l),
            child: Text(
              '${CareFormat.intervalAdvice(_type)} Each time you log one, '
              'the next due is worked out from it.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (_editing)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: SwitchListTile(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: Space.screen,
                ),
                title: const Text('Remind me'),
                subtitle: const Text(
                  'Shows under Up next on the Scan tab and the vehicle’s page.',
                ),
              ),
            ),
          Padding(
            padding: CareSheetBody.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save reminder'),
                ),
                if (_failed) const SaveError(),
                if (_editing) ...[
                  const SizedBox(height: Space.s),
                  TextButton.icon(
                    onPressed: _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size(44, 48),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    label: const Text('Delete reminder'),
                  ),
                ],
                const SizedBox(height: Space.l),
                const InfoNote(
                  icon: Icons.sticky_note_2_outlined,
                  text:
                      'The sticker your workshop leaves on the windscreen '
                      'usually shows the next service date and odometer.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Two fields side by side, or one above the other at large text sizes.
class _Pair extends StatelessWidget {
  const _Pair({required this.first, required this.second});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: Space.l),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: Space.m),
        Expanded(child: second),
      ],
    );
  }
}
