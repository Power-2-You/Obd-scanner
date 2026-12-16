import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/privacy/consent_repository.dart';
import '../../customer/customer_sync.dart';
import '../widgets/design_system.dart';

/// The one product the app is built around. Offered first when registering,
/// and used to recognise it in lists.
const iqProductName = "Boost N' Inflate IQ";

/// Reads a provider without throwing when it is not there. Screens that ask
/// for personal information are placed on other people's pages, and some of
/// those pages are shown on their own in tests.
T? watchOptional<T>(BuildContext context) => Provider.of<T?>(context);

/// Like [watchOptional] but does not rebuild when the provider changes.
T? readOptional<T>(BuildContext context) =>
    Provider.of<T?>(context, listen: false);

/// Whether a product the person adds reaches My Garage Hero: only when they
/// are signed in with account backup on (`CustomerSync.profileSyncEnabled`).
/// Otherwise it stays on this phone, and the app must not call adding it
/// "registering" it – nobody at My Garage Hero would know about it. Call from
/// a build method; it rebuilds when that changes.
bool productsReachUs(BuildContext context) {
  // The sync only speaks up once it next runs, so the backup switch is
  // watched too: turning it on or off changes the wording straight away.
  context.select<ConsentRepository?, bool>(
    (c) => c?.allows(ConsentKind.cloudBackup) ?? false,
  );
  return context.select<CustomerSync?, bool>(
    (s) => s?.profileSyncEnabled ?? false,
  );
}

/// Closes the keyboard when the person taps anywhere else. Number and phone
/// pads have no Return key on iPhone, so this is how they get out of them.
/// Pass it as a text field's `onTapOutside`.
void dismissKeyboard(PointerDownEvent _) =>
    FocusManager.instance.primaryFocus?.unfocus();

/// A thin progress ring around a child (usually the house mark): the design
/// system's [ScoreRing] in gold, the one accent, for the one number that
/// matters.
class CompletenessRing extends StatelessWidget {
  const CompletenessRing({
    super.key,
    required this.percent,
    this.size = 44,
    this.child,
  });

  /// 0 to 100.
  final int percent;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = percent.clamp(0, 100);
    return ScoreRing(
      value: p.toDouble(),
      size: size,
      strokeWidth: 3,
      center: child ?? const SizedBox.shrink(),
      semanticLabel: 'Profile $p% complete',
    );
  }
}

/// A quiet, tappable answer. Selected is shown by tint, weight and a tick, so
/// colour is never the only cue.
class OptionChip extends StatelessWidget {
  const OptionChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.background = BrandColors.surfaceHigh,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Material(
          color: selected
              ? BrandColors.yellow.withValues(alpha: 0.16)
              : background,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap == null
                ? null
                : () {
                    Haptics.select();
                    onTap!();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.l,
                vertical: Space.s + 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: BrandColors.yellow,
                    ),
                    const SizedBox(width: Space.xs + 2),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected
                            ? BrandColors.yellow
                            : BrandColors.lightGrey,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text field decoration whose label always sits on top and which says,
/// right in the field, that it is optional.
InputDecoration optionalField(
  String label, {
  String? helper,
  String? error,
  String hint = 'Optional',
  Widget? suffix,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  helperText: helper,
  helperMaxLines: 3,
  errorText: error,
  errorMaxLines: 3,
  suffixIcon: suffix,
  floatingLabelBehavior: FloatingLabelBehavior.always,
);

/// A read-only field that opens a picker (a state list, a date).
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
    this.icon = Icons.expand_more_rounded,
    this.hint = 'Optional',
  });

  final String label;
  final String? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final IconData icon;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null && value!.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: InputDecorator(
        isEmpty: false,
        decoration: InputDecoration(
          labelText: label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixIcon: hasValue && onClear != null
              ? IconButton(
                  tooltip: 'Clear $label',
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                )
              : Icon(icon, color: BrandColors.faint),
        ),
        child: Text(
          hasValue ? value! : hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            color: hasValue ? BrandColors.white : BrandColors.muted,
          ),
        ),
      ),
    );
  }
}

/// A tick that pops in. Marks a thing that is done.
class PopCheck extends StatelessWidget {
  const PopCheck({super.key, this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduced ? 1 : 0, end: 1),
        duration: reduced ? Duration.zero : Motion.slow,
        curve: Motion.pop,
        builder: (_, v, child) =>
            Transform.scale(scale: v.clamp(0.0, 1.4), child: child),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: BrandColors.success.withValues(alpha: 0.14),
          ),
          child: Icon(
            Icons.check_rounded,
            size: size * 0.54,
            color: BrandColors.success,
          ),
        ),
      ),
    );
  }
}

/// Two buttons of equal size, side by side. "Not now" is never smaller,
/// fainter or further away than "yes".
///
/// By default "yes" is the gold primary action. Pass [tonal] when the screen
/// already has its own gold primary action: both choices are then the same
/// quiet tonal button, so neither is pushed.
///
/// Above 150 % text the two stack, each the full width, so their words are
/// never broken mid-word on a small phone.
class EqualChoice extends StatelessWidget {
  const EqualChoice({
    super.key,
    required this.yesLabel,
    required this.onYes,
    required this.noLabel,
    required this.onNo,
    this.height = 48,
    this.tonal = false,
  });

  final String yesLabel;
  final VoidCallback? onYes;
  final String noLabel;
  final VoidCallback onNo;
  final double height;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final size = Size.fromHeight(height);
    final quiet = FilledButton.styleFrom(
      minimumSize: size,
      backgroundColor: BrandColors.surfaceHigh,
      foregroundColor: BrandColors.white,
    );
    final yes = FilledButton(
      style: tonal ? quiet : FilledButton.styleFrom(minimumSize: size),
      onPressed: onYes == null
          ? null
          : () {
              Haptics.tap();
              onYes!();
            },
      child: Text(yesLabel, textAlign: TextAlign.center),
    );
    final no = FilledButton(
      style: quiet,
      onPressed: () {
        Haptics.tap();
        onNo();
      },
      child: Text(noLabel, textAlign: TextAlign.center),
    );
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          yes,
          const SizedBox(height: Space.s),
          no,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: yes),
        const SizedBox(width: Space.s),
        Expanded(child: no),
      ],
    );
  }
}

/// Where what the person has entered is kept, in one plain line.
String storageNote({
  required bool hasAccount,
  required bool backupOn,
  bool syncFailed = false,
}) {
  if (!hasAccount) return 'Saved on this phone only.';
  if (!backupOn) return 'Saved on this phone. Account backup is off.';
  if (syncFailed) {
    return 'Saved on this phone. We could not reach your account just now '
        'and will try again.';
  }
  return 'Saved on this phone and backed up to your account.';
}

/// One full-width choice inside a bottom sheet, with a tick when chosen.
class SheetOptionRow extends StatelessWidget {
  const SheetOptionRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: () {
          Haptics.select();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.s,
              vertical: Space.s,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? BrandColors.yellow : BrandColors.white,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: BrandColors.yellow,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Animates its own height as [child] changes, except under Reduce Motion,
/// where it simply shows the child.
class SmoothSize extends StatelessWidget {
  const SmoothSize({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return AnimatedSize(
      duration: Motion.base,
      curve: Motion.enter,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}
