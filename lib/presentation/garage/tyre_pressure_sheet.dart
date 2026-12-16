import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_fields.dart';
import 'care_format.dart';

enum _Unit { psi, kpa }

/// The recommended cold pressures from the vehicle's tyre placard, typed in
/// psi or kPa (placards in Australia usually show both). Saved in psi.
class TyrePressureSheet extends StatefulWidget {
  const TyrePressureSheet({super.key, required this.vehicleId});
  final String vehicleId;

  static Future<void> open(BuildContext context, String vehicleId) =>
      showCareSheet<void>(
        context,
        (_) => TyrePressureSheet(vehicleId: vehicleId),
      );

  /// A believable range for car, 4WD and light-truck placards.
  static const double minPsi = 10, maxPsi = 150;

  @override
  State<TyrePressureSheet> createState() => _TyrePressureSheetState();
}

class _TyrePressureSheetState extends State<TyrePressureSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _front;
  late final TextEditingController _rear;
  _Unit _unit = _Unit.psi;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final p = context.read<VehicleCareRepository>().profileFor(
      widget.vehicleId,
    );
    _front = TextEditingController(text: _show(p.tyreFrontPsi));
    _rear = TextEditingController(text: _show(p.tyreRearPsi));
  }

  @override
  void dispose() {
    _front.dispose();
    _rear.dispose();
    super.dispose();
  }

  String _show(double? psi) {
    if (psi == null) return '';
    final v = _unit == _Unit.psi ? psi : psi * CareFormat.kpaPerPsi;
    return _unit == _Unit.psi
        ? formatReading(v, v == v.roundToDouble() ? 0 : 1)
        : '${v.round()}';
  }

  /// The typed value in psi, or null when empty or not a number.
  double? _psi(String text) {
    final v = CareFormat.parse(text);
    if (v == null) return null;
    return _unit == _Unit.psi ? v : v / CareFormat.kpaPerPsi;
  }

  void _switchUnit(_Unit u) {
    if (u == _unit) return;
    final front = _psi(_front.text);
    final rear = _psi(_rear.text);
    setState(() {
      _unit = u;
      _front.text = _show(front);
      _rear.text = _show(rear);
    });
  }

  String? _error(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final psi = _psi(v);
    if (psi == null ||
        psi < TyrePressureSheet.minPsi ||
        psi > TyrePressureSheet.maxPsi) {
      return _unit == _Unit.psi
          ? 'Enter the placard pressure in psi, e.g. 35'
          : 'Enter the placard pressure in kPa, e.g. 240';
    }
    return null;
  }

  String? _converted(String text) {
    final psi = _psi(text);
    if (psi == null || _error(text) != null) return null;
    return _unit == _Unit.psi
        ? '= ${CareFormat.kpa(psi)}'
        : '= ${formatReading(psi, 1)} psi';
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
      await care.setTyrePressures(
        widget.vehicleId,
        frontPsi: _psi(_front.text),
        rearPsi: _psi(_rear.text),
      );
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
    final unit = _unit == _Unit.psi ? 'psi' : 'kPa';
    return Form(
      key: _form,
      child: CareSheetBody(
        title: 'Tyre pressures',
        intro:
            'Use the cold pressures on the placard inside the driver’s door '
            '(or in the owner’s manual) – not the maximum printed on the '
            'tyre.',
        children: [
          Padding(
            padding: CareSheetBody.inset.copyWith(bottom: Space.l),
            child: SegmentedButton<_Unit>(
              segments: const [
                ButtonSegment(value: _Unit.psi, label: Text('psi')),
                ButtonSegment(value: _Unit.kpa, label: Text('kPa')),
              ],
              selected: {_unit},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _switchUnit(s.first),
            ),
          ),
          for (final (label, c) in [('Front', _front), ('Rear', _rear)])
            Padding(
              padding: CareSheetBody.inset.copyWith(bottom: Space.l),
              child: CareNumberField(
                controller: c,
                label: label,
                unit: unit,
                decimals: _unit == _Unit.psi,
                helper: _converted(c.text),
                validator: _error,
                onChanged: (_) => setState(() {}),
              ),
            ),
          Padding(
            padding: CareSheetBody.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save pressures'),
                ),
                if (_failed) const SaveError(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
