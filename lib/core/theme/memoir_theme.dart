import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

/// Builds deliberate dark and light Editorial ThemeData instances for MEMOIR 2.0.
abstract final class MemoirTheme {
  static ThemeData dark({bool? isAndroid}) =>
      _build(MemoirColors.dark, Brightness.dark, isAndroid: isAndroid);

  static ThemeData light() => _build(MemoirColors.light, Brightness.light);

  static ThemeData _build(
    MemoirColors colors,
    Brightness brightness, {
    bool? isAndroid,
  }) {
    final isAndroidDark = brightness == Brightness.dark &&
        (isAndroid ?? defaultTargetPlatform == TargetPlatform.android);
    final textTheme = MemoirTypography.buildTextTheme(colors);
    final ctaBg = brightness == Brightness.light ? colors.primaryText : colors.accent;
    final ctaFg = brightness == Brightness.light ? colors.background : colors.onAccent;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.onAccent,
      secondary: colors.primaryText,
      onSecondary: colors.background,
      error: colors.error,
      onError: Colors.white,
      surface: colors.surface,
      onSurface: colors.primaryText,
      outline: colors.divider,
      outlineVariant: colors.cardBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      cardColor: colors.surface,
      dividerColor: colors.divider,
      fontFamily: MemoirTypography.sansFamily,
      textTheme: textTheme,
      extensions: [colors],
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accent,
        selectionColor: colors.selection,
        selectionHandleColor: colors.accent,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        foregroundColor: colors.primaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: MemoirTypography.serif(
          color: colors.primaryText,
          size: 20,
          weight: 500,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.divider,
        thickness: 0.9,
        space: 1,
      ),
      iconTheme: IconThemeData(
        color: colors.secondaryText,
        size: MemoirLayout.iconMd,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        hintStyle: MemoirTypography.sans(
          color: colors.mutedText,
          size: 14,
        ),
        labelStyle: MemoirTypography.sans(
          color: colors.secondaryText,
          size: 13.5,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          borderSide: BorderSide(color: colors.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          borderSide: BorderSide(color: colors.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          borderSide: BorderSide(color: colors.accent, width: 1.25),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          borderSide: BorderSide(color: colors.error, width: 1.25),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: ctaBg,
          foregroundColor: ctaFg,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          ),
          textStyle: MemoirTypography.sans(
            color: ctaFg,
            size: 13.5,
            weight: 600,
            letterSpacing: 0.15,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ctaBg,
          foregroundColor: ctaFg,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          ),
          textStyle: MemoirTypography.sans(
            color: ctaFg,
            size: 13.5,
            weight: 600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primaryText,
          side: BorderSide(color: colors.cardBorder),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          ),
          textStyle: MemoirTypography.sans(
            color: colors.primaryText,
            size: 13.5,
            weight: 500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primaryText,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
          ),
          textStyle: MemoirTypography.sans(
            color: colors.primaryText,
            size: 13.5,
            weight: 500,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return isAndroidDark ? const Color(0xFFF7FBFD) : colors.primaryText;
            }
            return isAndroidDark ? const Color(0xFF839BA9) : colors.secondaryText;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return isAndroidDark
                  ? const Color(0xFF2D4352)
                  : colors.accentSubtle;
            }
            return isAndroidDark ? const Color(0xFF151C21) : colors.surface;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return BorderSide(
                color: isAndroidDark ? const Color(0xFF8FB6C8) : colors.accent,
                width: isAndroidDark ? 1.2 : 1.0,
              );
            }
            return BorderSide(color: colors.cardBorder);
          }),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
            ),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colors.mutedText.withValues(alpha: 0.45);
          }
          if (states.contains(WidgetState.selected)) {
            if (isAndroidDark) return const Color(0xFFF7FBFD);
            return brightness == Brightness.light
                ? colors.primaryText
                : colors.accent;
          }
          return isAndroidDark ? const Color(0xFF7B93A2) : colors.mutedText;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colors.elevatedSurface.withValues(alpha: 0.35);
          }
          if (states.contains(WidgetState.selected)) {
            return isAndroidDark
                ? const Color(0xFF4F7588)
                : colors.accentSubtle;
          }
          return isAndroidDark
              ? const Color(0xFF192229)
              : colors.elevatedSurface.withValues(alpha: 0.65);
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (isAndroidDark && states.contains(WidgetState.selected)) {
            return const Color(0xFF8FB6C8);
          }
          return colors.cardBorder;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isAndroidDark ? const Color(0xFF8FB6C8) : colors.accent;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(colors.onAccent),
        side: BorderSide(
          color: isAndroidDark ? const Color(0xFF708898) : colors.mutedText,
          width: 1.4,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: isAndroidDark ? const Color(0xFF8FB6C8) : colors.accent,
        inactiveTrackColor: colors.elevatedSurface,
        thumbColor: isAndroidDark
            ? const Color(0xFFF7FBFD)
            : (brightness == Brightness.light
                ? colors.primaryText
                : colors.accent),
        overlayColor: colors.accent.withValues(alpha: 0.16),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          side: BorderSide(color: colors.cardBorder),
        ),
        textStyle: MemoirTypography.sans(color: colors.primaryText, size: 13.5),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusLg),
          side: BorderSide(color: colors.cardBorder),
        ),
        titleTextStyle: MemoirTypography.serif(
          color: colors.primaryText,
          size: 21,
          weight: 500,
        ),
        contentTextStyle: MemoirTypography.sans(
          color: colors.secondaryText,
          size: 14,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MemoirLayout.radiusLg),
          ),
          side: BorderSide(color: colors.cardBorder),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.elevatedSurface,
        contentTextStyle: MemoirTypography.sans(
          color: colors.primaryText,
          size: 13.5,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          side: BorderSide(color: colors.cardBorder),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.elevatedSurface,
          borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
          border: Border.all(color: colors.cardBorder),
        ),
        textStyle: MemoirTypography.sans(
          color: colors.primaryText,
          size: 12,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: WidgetStateProperty.all(false),
        thickness: WidgetStateProperty.all(5),
        radius: const Radius.circular(8),
        thumbColor: WidgetStateProperty.all(
          colors.mutedText.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}
