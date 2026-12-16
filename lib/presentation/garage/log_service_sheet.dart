import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_fields.dart';
import 'care_format.dart';

/// Logs a service for a vehicle, or edits or deletes one already logged.
/// Saving reschedules the matching reminder; the person is told what the
/// next due is.
class LogServiceSheet extends StatefulWidget {
  const LogServiceSheet({
    super.key,
    required this.vehicleId,
    this.vehicleName,
    this.record,
    this.type,
  });

  final String vehicleId;
  final String? vehicleName;

  /// The service being edited; null logs a new one.
  final ServiceRecord? record;

  /// Preselected type for a new service.
  final ServiceType? type;

  static Future<void> open(
    BuildContext context, {
    required String vehicleId,
    String? vehicleName,
    ServiceRecord? record,
    ServiceType? type,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = await showCareSheet<String>(
      context,
      (_) => LogServiceSheet(
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        record: record,
        type: type,
      ),
    );
    if (message != null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  State<LogServiceSheet> createState() => _LogServiceSheetState();
}

class _LogServiceSheetState extends State<LogServiceSheet> {
  final _form = GlobalKey<FormState>();
  late ServiceType _type;
  late DateTime _date;
  late final TextEditingController _title;
  late final TextEditingController _odometer;
  late final TextEditingController _cost;
  late final TextEditingController _workshop;
  late final TextEditingController _notes;
  bool _remind = true;
  bool _saving = false;
  bool _failed = false;

  bool get _editing => widget.record != null;

  @override
  void initState() {
    super.initState();
    final care = context.read<VehicleCareRepository>();
    final r = widget.record;
    _type = r?.type ?? widget.type ?? ServiceType.oilAndFilter;
    _date = r?.date ?? CareDates.dateOnly(care.now);
    _title = TextEditingController(text: r?.title);
    // A new service starts from the latest odometer reading.
    final km = r != null
        ? r.odometerKm
        : care.profileFor(widget.vehicleId).odometerKm?.floorToDouble();
    _odometer = TextEditingController(
      text: km == null ? null : CareFormat.editable(km),
    );
    _cost = TextEditingController(
      text: r?.cost == null ? null : CareFormat.editable(r!.cost!),
    );
    _workshop = TextEditingController(text: r?.workshop);
    _notes = TextEditingController(text: r?.notes);
  }

  @override
  void dispose() {
    for (final c in [_title, _odometer, _cost, _workshop, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _odometerError(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final km = CareFormat.parse(v);
    if (km == null || km <= 0 || km > CareRules.maxOdometerKm) {
      return 'Enter the odometer in kilometres, e.g. 132,878';
    }
    return null;
  }

  String? _costError(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final c = CareFormat.parse(v);
    if (c == null || c < 0 || c > 1000000) {
      return 'Enter the cost in dollars, e.g. 249.95';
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
    setState(() {
      _saving = true;
      _failed = false;
    });
    final km = CareFormat.parse(_odometer.text);
    final cost = CareFormat.parse(_cost.text);
    try {
      final ServiceRecord saved;
      final existing = widget.record;
      if (existing != null) {
        saved = ServiceRecord(
          id: existing.id,
          vehicleId: existing.vehicleId,
          type: _type,
          date: _date,
          odometerKm: km,
          cost: cost,
          workshop: _workshop.text,
          notes: _notes.text,
          title: _title.text,
        );
        await care.updateRecord(saved);
      } else {
        saved = await care.logService(
          vehicleId: widget.vehicleId,
          type: _type,
          date: _date,
          odometerKm: km,
          cost: cost,
          workshop: _workshop.text,
          notes: _notes.text,
          title: _title.text,
          remind: _offerReminder(care) && _remind,
        );
      }
      Haptics.success();
      nav.pop(_confirmation(care, saved));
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

  /// "Service saved. Oil and filter: due 26 Oct 2027 · or at 62,000 km."
  String _confirmation(VehicleCareRepository care, ServiceRecord saved) {
    final verb = _editing ? 'Changes saved.' : 'Service saved.';
    for (final r in care.remindersFor(saved.vehicleId)) {
      if (r.matches(saved.type, saved.title) && r.lastDone == saved.date) {
        final due = care.statusOf(r);
        if (!r.isScheduled) return verb;
        final line = CareFormat.dueLine(due);
        return '$verb ${r.displayTitle}: '
            '${line[0].toLowerCase()}${line.substring(1)}.';
      }
    }
    return verb;
  }

  /// A new service of a kind with no reminder yet can start one.
  bool _offerReminder(VehicleCareRepository care) =>
      !_editing &&
      _type.hasTypicalInterval &&
      !care
          .remindersFor(widget.vehicleId)
          .any((r) => r.matches(_type, _title.text));

  Future<void> _delete() async {
    final care = context.read<VehicleCareRepository>();
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this service?'),
        content: const Text(
          'It’s removed from the history on this phone. Your reminders stay '
          'as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: BrandColors.muted),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await care.deleteRecord(widget.record!.id);
      nav.pop('Service deleted.');
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final care = context.watch<VehicleCareRepository>();
    final now = care.now;
    final profile = care.profileFor(widget.vehicleId);
    final offer = _offerReminder(care);
    final interval = CareFormat.typicalInterval(_type);
    final odometerHelper = !_editing && profile.odometerKm != null
        ? 'Your latest reading. Change it if it read differently then.'
        : !_editing
        ? 'Add it to be reminded by distance too.'
        : null;

    Widget field(Widget child) => Padding(
      padding: CareSheetBody.inset.copyWith(bottom: Space.l),
      child: child,
    );

    return Form(
      key: _form,
      child: CareSheetBody(
        title: _editing ? 'Edit service' : 'Log a service',
        intro: widget.vehicleName,
        children: [
          field(
            ServiceTypeField(
              value: _type,
              onChanged: (t) => setState(() => _type = t),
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
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'What was done',
                  hintText: 'e.g. Timing belt',
                ),
              ),
            ),
          field(
            CareDateField(
              label: 'Date',
              value: _date,
              firstDate: DateTime(1980),
              lastDate: CareDates.dateOnly(now),
              onChanged: (d) {
                if (d != null) setState(() => _date = d);
              },
            ),
          ),
          field(
            CareNumberField(
              controller: _odometer,
              label: 'Odometer',
              unit: 'km',
              helper: odometerHelper,
              validator: _odometerError,
            ),
          ),
          field(
            CareNumberField(
              controller: _cost,
              label: 'Cost (optional)',
              prefix: r'$ ',
              decimals: true,
              validator: _costError,
            ),
          ),
          field(
            TextFormField(
              controller: _workshop,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              decoration: const InputDecoration(
                labelText: 'Workshop (optional)',
                hintText: 'e.g. Smith’s Auto, or DIY',
              ),
            ),
          ),
          field(
            TextFormField(
              controller: _notes,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'Parts, oil grade, anything to remember',
                alignLabelWithHint: true,
              ),
            ),
          ),
          if (offer && interval != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: SwitchListTile(
                value: _remind,
                onChanged: (v) => setState(() => _remind = v),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: Space.screen,
                ),
                title: const Text('Remind me next time'),
                subtitle: Text(CareFormat.intervalAdvice(_type)),
              ),
            ),
          Padding(
            padding: CareSheetBody.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _save,
                  child: Text(_editing ? 'Save changes' : 'Save service'),
                ),
                if (_failed) const SaveError(),
                if (_editing) ...[
                  const SizedBox(height: Space.s),
                  TextButton.icon(
                    onPressed: _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: BrandColors.danger,
                      minimumSize: const Size(44, 48),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    label: const Text('Delete service'),
                  ),
                ],
                const SizedBox(height: Space.l),
                const InfoNote(
                  icon: Icons.lock_outline_rounded,
                  text:
                      'Your service history is stored on this phone only. '
                      'It isn’t backed up or shared.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
