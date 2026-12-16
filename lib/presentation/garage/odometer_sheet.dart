import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_fields.dart';
import 'care_format.dart';

/// Types in what the odometer reads now. Distance reminders are measured
/// against it.
class OdometerSheet extends StatefulWidget {
  const OdometerSheet({super.key, required this.vehicleId});
  final String vehicleId;

  static Future<void> open(BuildContext context, String vehicleId) =>
      showCareSheet<void>(context, (_) => OdometerSheet(vehicleId: vehicleId));

  @override
  State<OdometerSheet> createState() => _OdometerSheetState();
}

class _OdometerSheetState extends State<OdometerSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _km;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final km = context
        .read<VehicleCareRepository>()
        .profileFor(widget.vehicleId)
        .odometerKm;
    _km = TextEditingController(
      text: km == null ? null : CareFormat.editable(km.floorToDouble()),
    );
  }

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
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
    try {
      await care.setOdometer(widget.vehicleId, CareFormat.parse(_km.text)!);
      Haptics.success();
      nav.pop();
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
    final care = context.watch<VehicleCareRepository>();
    final p = care.profileFor(widget.vehicleId);
    final at = p.odometerAt;
    final fromCar = p.source == OdometerSource.readFromCar && at != null;
    return Form(
      key: _form,
      child: CareSheetBody(
        title: 'Odometer',
        intro:
            'What your odometer reads now. Reminders that are due by '
            'distance are checked against it.',
        children: [
          Padding(
            padding: CareSheetBody.inset.copyWith(bottom: Space.l),
            child: CareNumberField(
              controller: _km,
              label: 'Odometer',
              unit: 'km',
              textInputAction: TextInputAction.done,
              helper: fromCar
                  ? 'Read from your car ${CareFormat.when(at, care.now)}.'
                  : null,
              validator: (v) {
                final km = CareFormat.parse(v ?? '');
                if (km == null || km <= 0 || km > CareRules.maxOdometerKm) {
                  return 'Enter the odometer in kilometres, e.g. 132,878';
                }
                return null;
              },
            ),
          ),
          Padding(
            padding: CareSheetBody.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save odometer'),
                ),
                if (_failed) const SaveError(),
                const SizedBox(height: Space.l),
                const InfoNote(
                  icon: Icons.sensors_rounded,
                  text:
                      'When your IQ is connected and the car reports its '
                      'odometer, it’s updated here – after a quick check '
                      'that it’s this car. Not every car shares it.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
