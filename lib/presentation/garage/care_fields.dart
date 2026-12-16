import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';
import 'reminder_tile.dart';

/// Opens a garage form as a bottom sheet that can grow to full height and
/// scrolls above the keyboard.
Future<T?> showCareSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: builder,
    );

/// The layout of a garage sheet: a title (a heading for VoiceOver), an
/// optional sentence, then the content. Children set their own horizontal
/// inset ([CareSheetBody.inset]) so rows can run edge to edge.
class CareSheetBody extends StatelessWidget {
  const CareSheetBody({
    super.key,
    required this.title,
    this.intro,
    required this.children,
  });

  final String title;
  final String? intro;
  final List<Widget> children;

  /// The page margin, for children of a sheet.
  static const inset = EdgeInsets.symmetric(horizontal: Space.screen);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        bottom: Space.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inset,
            child: Semantics(
              header: true,
              child: Text(title, style: text.titleLarge),
            ),
          ),
          if (intro != null)
            Padding(
              padding: inset.copyWith(top: Space.s),
              child: Text(
                intro!,
                style: text.bodyMedium?.copyWith(color: BrandColors.muted),
              ),
            ),
          const SizedBox(height: Space.l),
          ...children,
        ],
      ),
    );
  }
}

/// A quiet label over a group of fields in a sheet.
class SheetLabel extends StatelessWidget {
  const SheetLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: CareSheetBody.inset.copyWith(top: Space.s, bottom: Space.m),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: BrandColors.muted),
      ),
    ),
  );
}

/// A date in a form: reads like a text field, opens the date picker.
class CareDateField extends StatelessWidget {
  const CareDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.helper,
    this.emptyText = 'Not set',
    this.clearable = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime firstDate;
  final DateTime lastDate;
  final String? helper;
  final String emptyText;

  /// Offers a button that empties the field.
  final bool clearable;

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    var initial = value ?? now;
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: label,
    );
    if (picked != null) onChanged(CareDates.dateOnly(picked));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = value;
    final shown = v == null ? emptyText : CareFormat.date(v);
    return Semantics(
      button: true,
      label: '$label, $shown',
      hint: 'Choose a date',
      excludeSemantics: true,
      onTap: () => _pick(context),
      child: Stack(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(Radii.control),
            onTap: () => _pick(context),
            child: InputDecorator(
              isEmpty: false,
              decoration: InputDecoration(
                labelText: label,
                helperText: helper,
                helperMaxLines: 3,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
              ),
              child: Text(
                shown,
                style: text.bodyLarge?.copyWith(
                  color: v == null ? BrandColors.muted : BrandColors.white,
                ),
              ),
            ),
          ),
          if (clearable && v != null)
            Positioned(
              right: 40,
              top: 4,
              child: IconButton(
                tooltip: 'Clear $label',
                onPressed: () => onChanged(null),
                icon: const Icon(Icons.close_rounded, size: 18),
                color: BrandColors.muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// A number in a form (kilometres, dollars, psi): the right keypad, typing
/// limited to digits and separators, the unit beside the value.
class CareNumberField extends StatelessWidget {
  const CareNumberField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.unit,
    this.prefix,
    this.decimals = false,
    this.validator,
    this.onChanged,
    this.textInputAction = TextInputAction.next,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;

  /// After the value ("km", "psi").
  final String? unit;

  /// Before the value ("\$").
  final String? prefix;
  final bool decimals;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimals),
      textInputAction: textInputAction,
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          decimals ? RegExp(r'[0-9.,]') : RegExp(r'[0-9,]'),
        ),
        LengthLimitingTextInputFormatter(12),
      ],
      autocorrect: false,
      enableSuggestions: false,
      // The number pad has no Return key, so tapping elsewhere closes it.
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      onChanged: onChanged,
      style: const TextStyle(
        color: BrandColors.white,
        fontFeatures: AppTheme.tabular,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
        suffixText: unit,
        prefixText: prefix,
      ),
      validator: validator,
    );
  }
}

/// The chosen service type, shown like a field; opens [pickServiceType].
class ServiceTypeField extends StatelessWidget {
  const ServiceTypeField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Type',
    this.options = ServiceType.values,
  });

  final ServiceType value;
  final ValueChanged<ServiceType> onChanged;
  final String label;
  final List<ServiceType> options;

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final t = await pickServiceType(context, selected: value, options: options);
    if (t != null) onChanged(t);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$label, ${value.label}',
      hint: 'Choose a different type',
      excludeSemantics: true,
      onTap: () => _pick(context),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.control),
        onTap: () => _pick(context),
        child: InputDecorator(
          isEmpty: false,
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            suffixIcon: const Icon(Icons.unfold_more_rounded, size: 20),
          ),
          child: Row(
            children: [
              Icon(serviceIcon(value), size: 20, color: BrandColors.lightGrey),
              const SizedBox(width: Space.m),
              Expanded(
                child: Text(
                  value.label,
                  style: text.bodyLarge?.copyWith(color: BrandColors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sheet listing service types with what each covers.
Future<ServiceType?> pickServiceType(
  BuildContext context, {
  required ServiceType selected,
  List<ServiceType> options = ServiceType.values,
}) => showCareSheet<ServiceType>(
  context,
  (ctx) => CareSheetBody(
    title: 'Type of service',
    children: [
      for (final t in options)
        _TypeOption(
          type: t,
          selected: t == selected,
          onTap: () => Navigator.pop(ctx, t),
        ),
    ],
  ),
);

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.type,
    required this.selected,
    required this.onTap,
  });
  final ServiceType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '${type.label}. ${type.about}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.screen,
            vertical: Space.m,
          ),
          child: Row(
            children: [
              ServiceBadge(type: type, size: 36),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(type.label, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(type.about, style: text.bodySmall),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: Space.s),
                const Icon(Icons.check_rounded, color: BrandColors.yellow),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A short "could not save" line that VoiceOver announces.
class SaveError extends StatelessWidget {
  const SaveError({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: Space.m),
    child: InfoNote(
      live: true,
      icon: Icons.error_outline_rounded,
      color: BrandColors.danger,
      text: 'Could not save on this phone. Please try again.',
    ),
  );
}
