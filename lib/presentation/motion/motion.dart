import 'package:flutter/material.dart';

/// One motion language for the whole app: the same few durations and curves
/// everywhere is what makes it feel designed rather than animated.
class Motion {
  const Motion._();

  /// Press feedback: the dip while a finger is down.
  static const press = Duration(milliseconds: 110);
  static const quick = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 320);
  static const slow = Duration(milliseconds: 560);
  static const hero = Duration(milliseconds: 900);

  /// Decelerating entrance – things arrive and settle.
  static const enter = Curves.easeOutCubic;

  /// Gentle overshoot for badges, selection and success moments.
  static const pop = Cubic(0.34, 1.56, 0.64, 1);

  /// Selection that slides between positions (the nav bar's gold pill).
  /// Quick to leave, soft to land, no overshoot.
  static const glide = Cubic(0.2, 0.8, 0.2, 1);

  /// Symmetric, for loops.
  static const loop = Curves.easeInOutSine;

  /// Honour the system "Reduce Motion" setting everywhere.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d], or nothing at all under Reduce Motion.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}
