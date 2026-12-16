import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'haptics.dart';

/// Press feedback for anything tappable that is not a Material button: it
/// dips slightly while a finger is down, gives a light haptic on tap, and is
/// a button to VoiceOver, Switch Control and a hardware keyboard.
///
/// Under Reduce Motion it dims instead of scaling. With [borderRadius] set it
/// also brightens a touch while pressed and draws a gold focus ring when
/// reached by keyboard.
///
/// It adds the button role and tap action but no label: wrap it in
/// `MergeSemantics` (or give the child a `Semantics` label) when the child is
/// several pieces of text that should be read as one.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.haptic = true,
    this.borderRadius,
    this.semanticLabel,
    this.semanticHint,
  });

  final Widget child;

  /// Null (with [onLongPress] null too) turns the feedback off.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Scale while pressed. 0.97 for cards and tiles, 0.94 for small chips.
  final double pressedScale;

  /// Play [Haptics.tap] on tap.
  final bool haptic;

  /// Shape of the press highlight and focus ring; none when null.
  final BorderRadius? borderRadius;
  final String? semanticLabel;
  final String? semanticHint;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _focused = false;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  void _tap() {
    if (widget.haptic) Haptics.tap();
    widget.onTap?.call();
  }

  @override
  void didUpdateWidget(covariant Pressable old) {
    super.didUpdateWidget(old);
    if (!_enabled) _down = false;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    var child = widget.child;
    final radius = widget.borderRadius;
    if (radius != null) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: _down ? const Color(0x0AFFFFFF) : const Color(0x00FFFFFF),
          borderRadius: radius,
          border: _focused
              ? Border.all(color: BrandColors.yellow, width: 2)
              : null,
        ),
        child: child,
      );
    }
    child = Motion.reduced(context)
        ? AnimatedOpacity(
            opacity: _down ? 0.72 : 1,
            duration: Motion.press,
            child: child,
          )
        : AnimatedScale(
            scale: _down ? widget.pressedScale : 1,
            duration: Motion.press,
            curve: Curves.easeOut,
            child: child,
          );

    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      hint: widget.semanticHint,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (widget.onTap != null) _tap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _set(true) : null,
          onTapUp: enabled ? (_) => _set(false) : null,
          onTapCancel: enabled ? () => _set(false) : null,
          onTap: widget.onTap == null ? null : _tap,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  _set(false);
                  if (widget.haptic) Haptics.select();
                  widget.onLongPress!();
                },
          child: child,
        ),
      ),
    );
  }
}
