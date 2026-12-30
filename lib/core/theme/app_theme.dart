import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'hairline.dart';

export 'hairline.dart';

/// The app's palette: ink on paper, for reading outdoors and in a garage.
/// Status colours carry the only strong colour on a screen.
class AppColors {
  const AppColors._();

  /// Titles, values, primary buttons.
  static const ink = Color(0xFF14171A);

  /// Body copy.
  static const body = Color(0xFF2B3036);

  /// Labels, units, captions. At least 4.5:1 on every surface.
  static const muted = Color(0xFF59616A);

  /// Decorative only (chevrons, dots). Too light for text: use [muted].
  static const faint = Color(0xFF9AA2AB);

  /// The page behind the cards.
  static const canvas = Color(0xFFF1F3F5);

  /// Cards, sheets, bars.
  static const surface = Color(0xFFFFFFFF);

  /// Panels, chips and fields on a card.
  static const surfaceRaised = Color(0xFFF4F6F8);
  static const surfaceHigh = Color(0xFFE6E9ED);

  /// Every outline and divider.
  static const hairline = kHairline;

  /// Unfilled part of gauges, rings, range bars and progress.
  static const track = Color(0xFFE2E6EA);

  /// The action colour is ink; text on it is [onAccent].
  static const accent = ink;
  static const onAccent = Color(0xFFFFFFFF);
  static const accentSoft = Color(0x1414171A);

  /// My Garage Hero gold. Used for one thing: the scanner panel – its lit
  /// connector pins and its button. Never text on a light surface.
  static const gold = Color(0xFFEBC565);

  /// Quiet text on the ink scanner panel.
  static const onInkMuted = Color(0xFFB4BBC3);

  // Status colours. They only ever mean status, never decoration.
  static const success = Color(0xFF13743B);
  static const caution = Color(0xFF9A4B00);
  static const danger = Color(0xFFBF2418);
  static const info = Color(0xFF1F5AB8);

  // Status tints behind status text.
  static const successSoft = Color(0x1A13743B);
  static const cautionSoft = Color(0x1A9A4B00);
  static const dangerSoft = Color(0x1ABF2418);
  static const infoSoft = Color(0x1A1F5AB8);
}

/// 4-pt spacing scale. Use these instead of ad-hoc numbers.
class Space {
  const Space._();
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Horizontal page margin on every screen.
  static const screen = 20.0;

  /// Vertical gap between sections.
  static const section = 28.0;
}

/// Corner radii. Bigger things get rounder corners.
class Radii {
  const Radii._();

  /// Cards, tiles, grouped lists.
  static const card = 12.0;

  /// Buttons, inputs, inner panels, snack bars.
  static const control = 10.0;

  /// Chips, badges, small tags.
  static const chip = 8.0;

  /// Bottom sheets and dialogs.
  static const sheet = 16.0;

  /// Fully round (capsules, pills, the nav bar).
  static const pill = 999.0;
}

/// Text roles beyond Material's ramp. Each derives from the theme's
/// [TextTheme], so the display face applies to every number.
///
/// ```dart
/// final t = Theme.of(context).textTheme;
/// Text('92', style: t.numeral(28));
/// Text('°C', style: t.unit(14));
/// ```
extension MghTextTheme on TextTheme {
  /// A reading: tabular figures (digits do not jitter as they change) and
  /// tracking that tightens slightly as the size grows.
  TextStyle numeral(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) => (displayMedium ?? const TextStyle()).copyWith(
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -0.005 * size,
    height: 1.08,
    fontFeatures: AppTheme.tabular,
    color: color,
  );

  /// The unit after a number ("°C", "km/h"): smaller, quieter.
  TextStyle unit(double size, {Color? color}) =>
      (labelMedium ?? const TextStyle()).copyWith(
        fontSize: size,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: color ?? AppColors.muted,
      );
}

class AppTheme {
  const AppTheme._();

  /// Cards and sheets. Same as [Radii.card].
  static const radius = Radii.card;

  /// Buttons, inputs, tiles. Same as [Radii.control].
  static const radiusControl = Radii.control;
  static const tabular = [FontFeature.tabularFigures()];

  /// Headings, fault codes and readings. Body copy uses the system font.
  static const displayFont = 'Barlow Semi Condensed';

  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.accent,
      onPrimary: AppColors.onAccent,
      secondary: AppColors.body,
      onSecondary: AppColors.onAccent,
      error: AppColors.danger,
      onError: AppColors.onAccent,
      surface: AppColors.canvas,
      onSurface: AppColors.ink,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: AppColors.canvas,
      surfaceContainerLow: AppColors.surface,
      surfaceContainer: AppColors.surface,
      surfaceContainerHigh: AppColors.surfaceRaised,
      surfaceContainerHighest: AppColors.surfaceHigh,
      onSurfaceVariant: AppColors.muted,
      outline: AppColors.hairline,
      outlineVariant: AppColors.hairline,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      // iOS idiom: a soft highlight while pressed, no ripples.
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x0A14171A),
      // Native iOS push/pop and edge-swipe-back on every platform.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );

    // Component styles below derive from this base so every one shares the
    // system font; the app's own ramp is [ramp].
    final text = base.textTheme.apply(
      bodyColor: AppColors.body,
      displayColor: AppColors.ink,
    );

    // The type ramp. Hierarchy comes from size and weight; sentence case,
    // no wide tracking. Numbers use the display styles (tabular figures).
    final ramp = text.copyWith(
      displayLarge: text.displayLarge?.copyWith(
        fontFamily: displayFont,
        fontSize: 40,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 1.1,
      ),
      // Hero numerals: gauges, scores.
      displayMedium: text.displayMedium?.copyWith(
        fontFamily: displayFont,
        fontSize: 38,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        height: 1.08,
        fontFeatures: tabular,
      ),
      // Tile numerals.
      displaySmall: text.displaySmall?.copyWith(
        fontFamily: displayFont,
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        height: 1.08,
        fontFeatures: tabular,
      ),
      headlineLarge: text.headlineLarge?.copyWith(
        fontFamily: displayFont,
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
        height: 1.15,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontFamily: displayFont,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        height: 1.15,
      ),
      headlineSmall: text.headlineSmall?.copyWith(
        fontFamily: displayFont,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        height: 1.2,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontFamily: displayFont,
        fontSize: 21,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      // Section titles.
      titleSmall: text.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      labelLarge: text.labelLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      // Reading labels ("Coolant") and quiet metadata.
      labelMedium: text.labelMedium?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: AppColors.muted,
      ),
      // Badges, chart axes, tick labels.
      labelSmall: text.labelSmall?.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: AppColors.muted,
      ),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 16, height: 1.45),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 13,
        color: AppColors.muted,
        height: 1.4,
      ),
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.control),
    );

    return base.copyWith(
      textTheme: ramp,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(
          fontFamily: displayFont,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
          letterSpacing: 0,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: const BorderSide(color: AppColors.hairline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.onAccent,
          disabledBackgroundColor: AppColors.surfaceHigh,
          // `faint` is 2.7:1 on this fill; `muted` is 5.1:1 and still reads as
          // quieter than an enabled label.
          disabledForegroundColor: AppColors.muted,
          minimumSize: const Size.fromHeight(54),
          elevation: 0,
          shape: controlShape,
          textStyle: text.labelLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          minimumSize: const Size.fromHeight(50),
          side: const BorderSide(color: AppColors.hairline),
          shape: controlShape,
          textStyle: text.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.accent,
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.accentSoft,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(
            fontSize: 11.5,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? AppColors.accent
                : AppColors.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? AppColors.accent
                : AppColors.muted,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: AppColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.6),
        ),
        prefixIconColor: AppColors.muted,
        suffixIconColor: AppColors.muted,
        labelStyle: text.bodyLarge?.copyWith(color: AppColors.muted),
        hintStyle: text.bodyLarge?.copyWith(color: AppColors.muted),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppColors.accent,
        selectionColor: AppColors.accent.withValues(alpha: 0.32),
        selectionHandleColor: AppColors.accent,
      ),
      chipTheme: base.chipTheme.copyWith(
        color: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.accent
              : AppColors.surfaceRaised,
        ),
        backgroundColor: AppColors.surfaceRaised,
        selectedColor: AppColors.accent,
        disabledColor: AppColors.surface,
        side: BorderSide.none,
        showCheckmark: false,
        checkmarkColor: AppColors.onAccent,
        labelStyle: text.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? AppColors.onAccent
                : AppColors.body,
          ),
        ),
        secondaryLabelStyle: text.labelLarge?.copyWith(
          fontSize: 14,
          color: AppColors.onAccent,
        ),
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.chip),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? AppColors.accent
                : AppColors.surfaceRaised,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? AppColors.onAccent
                : AppColors.body,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.hairline),
          ),
          shape: WidgetStatePropertyAll(controlShape),
          textStyle: WidgetStatePropertyAll(
            text.labelLarge?.copyWith(fontSize: 14),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? AppColors.faint
              : AppColors.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? (s.contains(WidgetState.disabled)
                    ? AppColors.accent.withValues(alpha: 0.4)
                    : AppColors.accent)
              : const Color(0xFFC3C9D0),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.accent
              : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(AppColors.onAccent),
        side: const BorderSide(color: AppColors.muted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.accent
              : AppColors.muted,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.accent,
        inactiveTrackColor: AppColors.track,
        thumbColor: AppColors.accent,
        overlayColor: AppColors.accent.withValues(alpha: 0.12),
        valueIndicatorColor: AppColors.ink,
        valueIndicatorTextStyle: text.labelMedium?.copyWith(
          fontSize: 13,
          color: AppColors.onAccent,
        ),
        trackHeight: 4,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.accent,
        linearTrackColor: AppColors.track,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
        borderRadius: BorderRadius.circular(2),
      ),
      // Colours only, so existing list rows keep their metrics.
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.muted,
        selectedColor: AppColors.accent,
        shape: controlShape,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.hairline,
        thickness: 0.6,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        modalBackgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: AppColors.faint,
        dragHandleSize: Size(36, 4),
        modalBarrierColor: Color(0x7314171A),
        elevation: 0,
        modalElevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(Radii.sheet),
          ),
          side: BorderSide(color: AppColors.hairline),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        barrierColor: const Color(0x7314171A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.sheet),
          side: const BorderSide(color: AppColors.hairline),
        ),
        titleTextStyle: text.titleLarge?.copyWith(
          fontFamily: displayFont,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: AppColors.ink,
        ),
        contentTextStyle: text.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          side: const BorderSide(color: AppColors.hairline),
        ),
        textStyle: text.bodyMedium?.copyWith(
          fontSize: 15,
          color: AppColors.ink,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: AppColors.onAccent),
        actionTextColor: AppColors.gold,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          side: const BorderSide(color: AppColors.hairline),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: text.labelMedium?.copyWith(
          fontSize: 13,
          color: AppColors.onAccent,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        waitDuration: const Duration(milliseconds: 400),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: AppColors.accent,
        labelColor: AppColors.ink,
        unselectedLabelColor: AppColors.muted,
        dividerColor: Colors.transparent,
        labelStyle: text.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: text.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: AppColors.danger,
        textColor: AppColors.onAccent,
        textStyle: text.labelSmall?.copyWith(color: AppColors.onAccent),
      ),
    );
  }
}
