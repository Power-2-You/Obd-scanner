import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../device/connection_controller.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'care_fields.dart';

class VehicleEditorScreen extends StatefulWidget {
  const VehicleEditorScreen({super.key, this.vehicle});
  final Vehicle? vehicle;

  /// Shown instead of "Read VIN from vehicle" while the demo is connected.
  static const demoVinNote =
      'The demo scanner has no real VIN – type yours in from the windscreen '
      'or registration papers.';

  static Future<void> open(BuildContext context, {Vehicle? vehicle}) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => VehicleEditorScreen(vehicle: vehicle),
        ),
      );

  @override
  State<VehicleEditorScreen> createState() => _VehicleEditorScreenState();
}

class _VehicleEditorScreenState extends State<VehicleEditorScreen> {
  final _form = GlobalKey<FormState>();
  late final _make = TextEditingController(text: widget.vehicle?.make);
  late final _model = TextEditingController(text: widget.vehicle?.model);
  late final _year = TextEditingController(
    text: widget.vehicle?.year?.toString(),
  );
  late final _engine = TextEditingController(text: widget.vehicle?.engine);
  late final _nickname = TextEditingController(text: widget.vehicle?.nickname);
  late final _vin = TextEditingController(text: widget.vehicle?.vin);
  bool _readingVin = false;
  bool _saving = false;
  bool _failed = false;
  String? _vinNote;

  @override
  void dispose() {
    for (final c in [_make, _model, _year, _engine, _nickname, _vin]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _readVin() async {
    final connection = context.read<ConnectionController>();
    // The demo's VIN belongs to no real car, so it never fills in one.
    if (connection.isSimulated) return;
    final session = connection.session;
    if (session == null) return;
    setState(() {
      _readingVin = true;
      _vinNote = null;
    });
    try {
      final vin = await session.readVin();
      if (!mounted) return;
      setState(() {
        if (vin == null) {
          _vinNote =
              'This vehicle did not report a VIN. You can type it in from '
              'the windscreen or registration papers.';
        } else {
          _vin.text = vin;
          _vinNote = 'VIN read from the vehicle.';
        }
      });
    } on AppException catch (e) {
      // The read can fail after the editor was closed.
      if (mounted) setState(() => _vinNote = e.userMessage);
    } finally {
      if (mounted) setState(() => _readingVin = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) {
      Haptics.warn();
      return;
    }
    _saving = true;
    if (_failed) setState(() => _failed = false);
    final repo = context.read<VehicleRepository>();
    final nav = Navigator.of(context);
    final year = int.tryParse(_year.text.trim());
    final vin = _vin.text.trim().toUpperCase();
    final existing = widget.vehicle;
    try {
      if (existing == null) {
        await repo.add(
          make: _make.text,
          model: _model.text,
          year: year,
          engine: _engine.text,
          vin: vin.isEmpty ? null : vin,
          nickname: _nickname.text,
        );
      } else {
        await repo.update(
          existing.copyWith(
            make: _make.text.trim(),
            model: _model.text.trim(),
            year: year,
            engine: _engine.text.trim(),
            nickname: _nickname.text.trim(),
            vin: vin.isEmpty ? null : vin,
            clearVin: vin.isEmpty,
          ),
        );
      }
    } catch (_) {
      // Nothing was saved (a full disk, or a garage that could not be
      // opened and is never written over): say so, and keep the form.
      _saving = false;
      Haptics.warn();
      if (mounted) setState(() => _failed = true);
      return;
    }
    Haptics.success();
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final connection = context.watch<ConnectionController>();
    final demo = connection.isReady && connection.isSimulated;
    final canReadVin = connection.isReady && !connection.isSimulated;
    final isNew = widget.vehicle == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'Add vehicle' : 'Edit vehicle'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s,
              Space.screen,
              Space.xl,
            ),
            children: [
              _field(_make, 'Make', 'e.g. Toyota', required: true),
              _field(_model, 'Model', 'e.g. HiLux', required: true),
              _field(
                _year,
                'Year',
                'e.g. 2019',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                validator: (v) {
                  if (v == null || v.isEmpty) return null;
                  final y = int.tryParse(v);
                  final max = DateTime.now().year + 1;
                  if (y == null || y < 1980 || y > max) {
                    return 'Enter a year between 1980 and $max';
                  }
                  return null;
                },
              ),
              _field(
                _engine,
                'Engine',
                'e.g. 2.8L turbo diesel',
                capitalization: TextCapitalization.none,
              ),
              _field(_nickname, 'Nickname (optional)', 'e.g. Work ute'),
              const SectionTitle(
                'VIN (optional)',
                padding: EdgeInsets.fromLTRB(4, Space.s, 4, Space.m),
              ),
              TextFormField(
                controller: _vin,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp('[A-HJ-NPR-Za-hj-npr-z0-9]'),
                  ),
                  LengthLimitingTextInputFormatter(17),
                ],
                decoration: const InputDecoration(
                  labelText: 'VIN',
                  hintText: '17 letters and numbers',
                ),
                validator: (v) {
                  final s = (v ?? '').trim().toUpperCase();
                  if (s.isEmpty) return null;
                  return Vehicle.vinPattern.hasMatch(s)
                      ? null
                      : 'A VIN has 17 letters and numbers (no I, O or Q)';
                },
              ),
              const SizedBox(height: Space.m),
              InfoNote(
                icon: Icons.lock_outline,
                text: AppConfig.aiConfigured
                    ? 'Your VIN is stored only on this phone. It is never sent '
                          'to the AI mechanic and is hidden in shared reports '
                          'and logs.'
                    : 'Your VIN is stored only on this phone and is hidden in '
                          'shared reports and logs.',
              ),
              if (demo) ...[
                const SizedBox(height: Space.s),
                const InfoNote(text: VehicleEditorScreen.demoVinNote),
              ] else if (canReadVin) ...[
                const SizedBox(height: Space.s),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _readingVin ? null : _readVin,
                    icon: _readingVin
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.qr_code_scanner_rounded, size: 20),
                    label: const Text('Read VIN from vehicle'),
                  ),
                ),
              ],
              if (_vinNote != null) ...[
                const SizedBox(height: Space.s),
                InfoNote(text: _vinNote!),
              ],
              const SizedBox(height: Space.xl),
              FilledButton(
                onPressed: _save,
                child: Text(isNew ? 'Add to garage' : 'Save changes'),
              ),
              if (_failed) const SaveError(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String hint, {
    bool required = false,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    String? Function(String?)? validator,
    TextCapitalization capitalization = TextCapitalization.words,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: Space.l),
    child: TextFormField(
      controller: c,
      keyboardType: keyboard,
      inputFormatters: formatters,
      textCapitalization: capitalization,
      textInputAction: TextInputAction.next,
      // Autocorrect turns "HiLux" into "Hilux" and engine codes into words.
      autocorrect: false,
      // The number pad has no Return key, so tapping elsewhere closes it.
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      style: const TextStyle(color: BrandColors.white),
      decoration: InputDecoration(labelText: label, hintText: hint),
      validator:
          validator ??
          (required
              ? (v) => (v == null || v.trim().isEmpty)
                    ? '$label is required'
                    : null
              : null),
    ),
  );
}
