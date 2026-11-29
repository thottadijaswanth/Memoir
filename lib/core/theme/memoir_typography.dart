import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';

/// Typographic tokens combining Lora (reflective serif) and Inter (quiet UI sans).
abstract final class MemoirTypography {
  static const String serifFamily = 'Lora';
  static const String sansFamily = 'Inter';

  static TextStyle serif({
    required Color color,
    double size = 20,
    double weight = 500,
    double height = 1.45,
    double letterSpacing = -0.2,
    FontStyle fontStyle = FontStyle.normal,
  }) {
    return TextStyle(
      fontFamily: serifFamily,
      color: color,
      fontSize: size,
      height: height,
      letterSpacing: letterSpacing,
      fontStyle: fontStyle,
      fontVariations: [FontVariation('wght', weight)],
    );
  }

  static TextStyle sans({
    required Color color,
    double size = 14,
    double weight = 400,
    double height = 1.5,
    double letterSpacing = 0,
  }) {
    return TextStyle(
      fontFamily: sansFamily,
      color: color,
      fontSize: size,
      height: height,
      letterSpacing: letterSpacing,
      fontVariations: [FontVariation('wght', weight)],
    );
  }

  static TextTheme buildTextTheme(MemoirColors colors) {
    return TextTheme(
      displaySmall: serif(
        color: colors.primaryText,
        size: 30,
        weight: 500,
        height: 1.25,
        letterSpacing: -0.4,
      ),
      headlineMedium: serif(
        color: colors.primaryText,
        size: 24,
        weight: 500,
        height: 1.3,
        letterSpacing: -0.3,
      ),
      headlineSmall: serif(
        color: colors.primaryText,
        size: 20,
        weight: 500,
        height: 1.35,
        letterSpacing: -0.2,
      ),
      titleLarge: serif(
        color: colors.primaryText,
        size: 18,
        weight: 500,
        height: 1.4,
      ),
      titleMedium: sans(
        color: colors.primaryText,
        size: 15,
        weight: 500,
        height: 1.4,
      ),
      titleSmall: sans(
        color: colors.secondaryText,
        size: 13,
        weight: 500,
        height: 1.4,
        letterSpacing: 0.1,
      ),
      bodyLarge: sans(
        color: colors.primaryText,
        size: 16,
        weight: 400,
        height: 1.65,
      ),
      bodyMedium: sans(
        color: colors.secondaryText,
        size: 14,
        weight: 400,
        height: 1.55,
      ),
      bodySmall: sans(
        color: colors.mutedText,
        size: 12.5,
        weight: 400,
        height: 1.45,
      ),
      labelLarge: sans(
        color: colors.primaryText,
        size: 14,
        weight: 500,
        height: 1.3,
      ),
      labelMedium: sans(
        color: colors.secondaryText,
        size: 12,
        weight: 500,
        height: 1.3,
        letterSpacing: 0.2,
      ),
      labelSmall: sans(
        color: colors.mutedText,
        size: 11,
        weight: 500,
        height: 1.3,
        letterSpacing: 0.3,
      ),
    );
  }
}
