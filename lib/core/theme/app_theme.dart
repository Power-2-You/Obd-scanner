import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'lit_edge.dart';

export 'lit_edge.dart';

/// My Garage Hero brand palette.
class BrandColors {
  const BrandColors._();

  // Brand colours (supplied).
  static const yellow = Color(0xFFEBC565);
  static const lightGrey = Color(0xFFF3F3F3);
  static const white = Color(0xFFFFFFFF);
  static const charcoal = Color(0xFF17191C);

  // Derived tones for a dark automotive UI. Depth comes from these tonal
  // steps and a lit top edge, not from borders or shadows.
  static const surface = Color(0xFF1C1F23);
  static const surfaceRaised = Color(0xFF23272C);
  static const surfaceHigh = Color(0xFF2B3036);
  static const outline = Color(0xFF30353B);
  static const muted = Color(0xFF9AA1A9);

  /// Decorative only (chevrons, track lines, dots). It is below 4.5:1 on every
  /// surface, so never use it for text – use [muted].
  static const faint = Color(0xFF6B727A);
  static const yellowDeep = Color(0xFFC79E3F);
  static const yellowSoft = Color(0x26EBC565);

  /// The bright head of a gauge arc or chart line. Decorative, never text.
  static const yellowBright = Color(0xFFF8E3A3);

  // Status colours. They only ever mean status – never decoration.
  static const success = Color(0xFF4FD08C);
  static const caution = Color(0xFFFFA24A);
  static const danger = Color(0xFFFF5E55);
  static const info = Color(0xFF7DB7FF);

  // Status tints (12 %) for pill and chip backgrounds behind status text.
  static const successSoft = Color(0x1F4FD08C);
  static const cautionSoft = Color(0x1FFFA24A);
  static const dangerSoft = Color(0x1FFF5E55);
  static const infoSoft = Color(0x1F7DB7FF);

  // Light, not lines: the 1-px lit top edge of every surface.
  /// Cards and raised surfaces (white 7 %).
  static const litEdge = kLitEdge;

  /// Floating glass chrome, sheets and dialogs (white 12 %).
  static const litEdgeStrong = Color(0x1FFFFFFF);

  /// The emphasis card (gold 45 %).
  static const litEdgeGold = Color(0x73EBC565);

  // Card fills, top → bottom: a little lighter at the top, as if lit from
  // above. Every step keeps `muted` text above 4.5:1.
  static const cardTop = Color(0xFF23262B);
  static const cardBottom = Color(0xFF1B1D21);
  static const raisedTop = Color(0xFF2C3036);
  static const raisedBottom = Color(0xFF25292E);
  static const emphasisTop = Color(0xFF302E28);
  static const emphasisBottom = Color(0xFF1E1F21);

  /// Sheets and dialogs.
  static const sheet = Color(0xFF202328);

  /// Translucent fill for floating glass chrome; always over a blur.
  static const glass = Color(0xC21E2125);

  /// Unfilled track of gauges, rings, range bars and progress.
  static const track = Color(0xFF2A2E34);

  /// Hairline grid in charts (white 6 %).
  static const grid = Color(0x0FFFFFFF);

  static const yellowGradient = LinearGradient(
    colors: [Color(0xFFF4D98C), yellow, yellowDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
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
  static const card = 22.0;

  /// Buttons, inputs, inner panels, snack bars.
  static const control = 14.0;

  /// Chips, badges, small tags.
  static const chip = 12.0;

  /// Bottom sheets and dialogs.
  static const sheet = 28.0;

  /// Fully round (capsules, pills, the nav bar).
  static const pill = 999.0;
}

/// Tonal elevation, expressed as fills. Level 0 is the canvas
/// ([BrandColors.charcoal] under `MghBackdrop`); each step up is a little
/// lighter and carries a lit top edge.
class Surfaces {
  const Surfaces._();

  /// Level 1 – a card on the canvas.
  static const card = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [BrandColors.cardTop, BrandColors.cardBottom],
  );

  /// Level 2 – a panel, chip or control on a card.
  static const raised = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [BrandColors.raisedTop, BrandColors.raisedBottom],
  );

  /// The one card per screen that matters most: a faint warm gold tint.
  static const emphasis = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [BrandColors.emphasisTop, BrandColors.emphasisBottom],
  );

  /// Level 3 – floating glass chrome (nav bar). Translucent; sits on a blur.
  static const glass = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xCC272B31), BrandColors.glass],
  );

  /// Value arcs (gauges, rings): deep gold at the start, bright at the head.
  static const goldSweep = [
    BrandColors.yellowDeep,
    BrandColors.yellow,
    BrandColors.yellowBright,
  ];
}

/// Text roles beyond Material's ramp. Each derives from the theme's
/// [TextTheme], so the one system font applies everywhere.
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
    letterSpacing: -0.025 * size,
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
        color: color ?? BrandColors.muted,
      );
}

class AppTheme {
  const AppTheme._();

  /// Cards and sheets. Same as [Radii.card].
  static const radius = Radii.card;

  /// Buttons, inputs, tiles. Same as [Radii.control].
  static const radiusControl = Radii.control;
  static const tabular = [FontFeature.tabularFigures()];

  static ThemeData dark() {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: BrandColors.yellow,
      onPrimary: BrandColors.charcoal,
      secondary: BrandColors.lightGrey,
      onSecondary: BrandColors.charcoal,
      error: BrandColors.danger,
      onError: BrandColors.white,
      surface: BrandColors.charcoal,
      onSurface: BrandColors.white,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: BrandColors.charcoal,
      surfaceContainerLow: BrandColors.surface,
      surfaceContainer: BrandColors.surface,
      surfaceContainerHigh: BrandColors.surfaceRaised,
      surfaceContainerHighest: BrandColors.surfaceHigh,
      onSurfaceVariant: BrandColors.muted,
      outline: BrandColors.outline,
      outlineVariant: BrandColors.outline,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: BrandColors.charcoal,
      // iOS idiom: a soft highlight while pressed, no ripples.
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x0FFFFFFF),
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
      bodyColor: BrandColors.lightGrey,
      displayColor: BrandColors.white,
    );

    // The type ramp. Hierarchy comes from size and weight; sentence case,
    // no wide tracking. Numbers use the display styles (tabular figures).
    final ramp = text.copyWith(
      displayLarge: text.displayLarge?.copyWith(
        fontSize: 40,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.2,
        height: 1.1,
      ),
      // Hero numerals: gauges, scores.
      displayMedium: text.displayMedium?.copyWith(
        fontSize: 34,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.85,
        height: 1.08,
        fontFeatures: tabular,
      ),
      // Tile numerals.
      displaySmall: text.displaySmall?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.7,
        height: 1.08,
        fontFeatures: tabular,
      ),
      headlineLarge: text.headlineLarge?.copyWith(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        height: 1.15,
      ),
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.15,
      ),
      headlineSmall: text.headlineSmall?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.2,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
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
        color: BrandColors.muted,
      ),
      // Badges, chart axes, tick labels.
      labelSmall: text.labelSmall?.copyWith(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: BrandColors.muted,
      ),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 16, height: 1.45),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: 13,
        color: BrandColors.muted,
        height: 1.4,
      ),
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.control),
    );

    return base.copyWith(
      textTheme: ramp,
      appBarTheme: AppBarTheme(
        backgroundColor: BrandColors.charcoal,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: BrandColors.white,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: LitEdgeBorder(borderRadius: BorderRadius.circular(Radii.card)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BrandColors.yellow,
          foregroundColor: BrandColors.charcoal,
          disabledBackgroundColor: BrandColors.surfaceHigh,
          // `faint` is 2.7:1 on this fill; `muted` is 5.1:1 and still reads as
          // quieter than an enabled label.
          disabledForegroundColor: BrandColors.muted,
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
          foregroundColor: BrandColors.white,
          minimumSize: const Size.fromHeight(50),
          side: const BorderSide(color: BrandColors.outline),
          shape: controlShape,
          textStyle: text.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: BrandColors.yellow,
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: BrandColors.yellowSoft,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(
            fontSize: 11.5,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? BrandColors.yellow
                : BrandColors.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? BrandColors.yellow
                : BrandColors.muted,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BrandColors.surfaceRaised,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: BrandColors.yellow, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: BrandColors.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: const BorderSide(color: BrandColors.danger, width: 1.6),
        ),
        prefixIconColor: BrandColors.muted,
        suffixIconColor: BrandColors.muted,
        labelStyle: text.bodyLarge?.copyWith(color: BrandColors.muted),
        hintStyle: text.bodyLarge?.copyWith(color: BrandColors.muted),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: BrandColors.yellow,
        selectionColor: BrandColors.yellow.withValues(alpha: 0.32),
        selectionHandleColor: BrandColors.yellow,
      ),
      chipTheme: base.chipTheme.copyWith(
        color: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? BrandColors.yellow
              : BrandColors.surfaceRaised,
        ),
        backgroundColor: BrandColors.surfaceRaised,
        selectedColor: BrandColors.yellow,
        disabledColor: BrandColors.surface,
        side: BorderSide.none,
        showCheckmark: false,
        checkmarkColor: BrandColors.charcoal,
        labelStyle: text.labelLarge?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: WidgetStateColor.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? BrandColors.charcoal
                : BrandColors.lightGrey,
          ),
        ),
        secondaryLabelStyle: text.labelLarge?.copyWith(
          fontSize: 14,
          color: BrandColors.charcoal,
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
                ? BrandColors.yellow
                : BrandColors.surfaceRaised,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? BrandColors.charcoal
                : BrandColors.lightGrey,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: BrandColors.outline),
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
              ? BrandColors.faint
              : s.contains(WidgetState.selected)
              ? BrandColors.charcoal
              : BrandColors.lightGrey,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? (s.contains(WidgetState.disabled)
                    ? BrandColors.yellow.withValues(alpha: 0.4)
                    : BrandColors.yellow)
              : BrandColors.surfaceHigh,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? BrandColors.yellow
              : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(BrandColors.charcoal),
        side: const BorderSide(color: BrandColors.muted, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? BrandColors.yellow
              : BrandColors.muted,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: BrandColors.yellow,
        inactiveTrackColor: BrandColors.track,
        thumbColor: BrandColors.yellow,
        overlayColor: BrandColors.yellow.withValues(alpha: 0.12),
        valueIndicatorColor: BrandColors.surfaceHigh,
        valueIndicatorTextStyle: text.labelMedium?.copyWith(
          fontSize: 13,
          color: BrandColors.white,
        ),
        trackHeight: 4,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: BrandColors.yellow,
        linearTrackColor: BrandColors.track,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
        borderRadius: BorderRadius.circular(2),
      ),
      // Colours only, so existing list rows keep their metrics.
      listTileTheme: ListTileThemeData(
        iconColor: BrandColors.muted,
        selectedColor: BrandColors.yellow,
        shape: controlShape,
      ),
      dividerTheme: const DividerThemeData(
        color: BrandColors.outline,
        thickness: 0.6,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: BrandColors.sheet,
        modalBackgroundColor: BrandColors.sheet,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: Color(0x40FFFFFF),
        dragHandleSize: Size(36, 4),
        modalBarrierColor: Color(0x9E000000),
        elevation: 0,
        modalElevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: LitEdgeBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(Radii.sheet),
          ),
          edge: BrandColors.litEdgeStrong,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: BrandColors.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        barrierColor: const Color(0x9E000000),
        shape: LitEdgeBorder(
          borderRadius: BorderRadius.circular(Radii.sheet),
          edge: BrandColors.litEdgeStrong,
        ),
        titleTextStyle: text.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: BrandColors.white,
        ),
        contentTextStyle: text.bodyMedium?.copyWith(fontSize: 15, height: 1.45),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: BrandColors.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: LitEdgeBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          edge: BrandColors.litEdgeStrong,
        ),
        textStyle: text.bodyMedium?.copyWith(
          fontSize: 15,
          color: BrandColors.white,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: BrandColors.surfaceHigh,
        contentTextStyle: text.bodyMedium?.copyWith(color: BrandColors.white),
        actionTextColor: BrandColors.yellow,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: LitEdgeBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          edge: BrandColors.litEdgeStrong,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: BrandColors.surfaceHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: text.labelMedium?.copyWith(
          fontSize: 13,
          color: BrandColors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        waitDuration: const Duration(milliseconds: 400),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: BrandColors.yellow,
        labelColor: BrandColors.white,
        unselectedLabelColor: BrandColors.muted,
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
        backgroundColor: BrandColors.danger,
        textColor: BrandColors.white,
        textStyle: text.labelSmall?.copyWith(color: BrandColors.white),
      ),
    );
  }
}
