import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

/// Builds deliberate dark and light Editorial ThemeData instances for MEMOIR 2.0.
abstract final class MemoirTheme {
  static ThemeData dark() => _build(MemoirColors.dark, Brightness.dark);

  static ThemeData light() => _build(MemoirColors.light, Brightness.light);

  static ThemeData _build(MemoirColors colors, Brightness brightness) {
    final textTheme = MemoirTypography.buildTextTheme(colors);
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.onAccent,
      secondary: colors.bronze,
      onSecondary: colors.onAccent,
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
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
          ),
          textStyle: MemoirTypography.sans(
            color: colors.onAccent,
            size: 13.5,
            weight: 600,
            letterSpacing: 0.15,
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
          foregroundColor: colors.secondaryText,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
          ),
          textStyle: MemoirTypography.sans(
            color: colors.secondaryText,
            size: 13.5,
            weight: 500,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.accent;
            }
            return colors.secondaryText;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.accentSubtle;
            }
            return colors.surface;
          }),
          side: WidgetStateProperty.all(BorderSide(color: colors.cardBorder)),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
            ),
          ),
        ),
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
