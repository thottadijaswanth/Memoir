import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for MEMOIR's dark charcoal and warm paper light themes.
@immutable
class MemoirColors extends ThemeExtension<MemoirColors> {
  const MemoirColors({
    required this.background,
    required this.surface,
    required this.elevatedSurface,
    required this.primaryText,
    required this.secondaryText,
    required this.mutedText,
    required this.accent,
    required this.accentSubtle,
    required this.divider,
    required this.error,
    required this.success,
    required this.warning,
    required this.selection,
    required this.isDark,
  });

  final Color background;
  final Color surface;
  final Color elevatedSurface;
  final Color primaryText;
  final Color secondaryText;
  final Color mutedText;
  final Color accent;
  final Color accentSubtle;
  final Color divider;
  final Color error;
  final Color success;
  final Color warning;
  final Color selection;
  final bool isDark;

  static const dark = MemoirColors(
    background: Color(0xFF171918),
    surface: Color(0xFF202321),
    elevatedSurface: Color(0xFF292C29),
    primaryText: Color(0xFFF0EEE9),
    secondaryText: Color(0xFFB8B5AE),
    mutedText: Color(0xFF85857D),
    accent: Color(0xFFC9B78A),
    accentSubtle: Color(0x26C9B78A),
    divider: Color(0xFF383A37),
    error: Color(0xFFC97373),
    success: Color(0xFF7D9C80),
    warning: Color(0xFFC9A66B),
    selection: Color(0x38C9B78A),
    isDark: true,
  );

  static const light = MemoirColors(
    background: Color(0xFFF4F0E7),
    surface: Color(0xFFFFFFFF),
    elevatedSurface: Color(0xFFECE8DF),
    primaryText: Color(0xFF35332F),
    secondaryText: Color(0xFF6F6B63),
    mutedText: Color(0xFF8B867E),
    accent: Color(0xFF857451),
    accentSubtle: Color(0x1F857451),
    divider: Color(0xFFDDD8CF),
    error: Color(0xFFB25454),
    success: Color(0xFF4F7353),
    warning: Color(0xFFA0793B),
    selection: Color(0x30857451),
    isDark: false,
  );

  @override
  MemoirColors copyWith({
    Color? background,
    Color? surface,
    Color? elevatedSurface,
    Color? primaryText,
    Color? secondaryText,
    Color? mutedText,
    Color? accent,
    Color? accentSubtle,
    Color? divider,
    Color? error,
    Color? success,
    Color? warning,
    Color? selection,
    bool? isDark,
  }) {
    return MemoirColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      primaryText: primaryText ?? this.primaryText,
      secondaryText: secondaryText ?? this.secondaryText,
      mutedText: mutedText ?? this.mutedText,
      accent: accent ?? this.accent,
      accentSubtle: accentSubtle ?? this.accentSubtle,
      divider: divider ?? this.divider,
      error: error ?? this.error,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      selection: selection ?? this.selection,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  MemoirColors lerp(covariant ThemeExtension<MemoirColors>? other, double t) {
    if (other is! MemoirColors) return this;
    return MemoirColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      elevatedSurface: Color.lerp(elevatedSurface, other.elevatedSurface, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSubtle: Color.lerp(accentSubtle, other.accentSubtle, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      error: Color.lerp(error, other.error, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      selection: Color.lerp(selection, other.selection, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension MemoirThemeLookup on BuildContext {
  MemoirColors get memoirColors =>
      Theme.of(this).extension<MemoirColors>() ?? MemoirColors.dark;
}
