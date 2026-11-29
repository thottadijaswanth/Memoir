import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for MEMOIR 2.0's Editorial Design System:
/// Warm ivory & parchment light theme + nocturnal ink dark theme,
/// paired with deep burgundy and muted bronze accents.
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
    required this.onAccent,
    required this.bronze,
    required this.bronzeSubtle,
    required this.divider,
    required this.cardBorder,
    required this.cardShadow,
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

  /// Deep editorial burgundy accent (crimson-wine on light ivory, luminous rose-burgundy on dark ink).
  final Color accent;
  final Color accentSubtle;
  final Color onAccent;

  /// Muted antique bronze secondary accent for literary flourishes, dates, and milestones.
  final Color bronze;
  final Color bronzeSubtle;

  final Color divider;
  final Color cardBorder;
  final Color cardShadow;
  final Color error;
  final Color success;
  final Color warning;
  final Color selection;
  final bool isDark;

  static const dark = MemoirColors(
    background: Color(0xFF141211),
    surface: Color(0xFF1D1918),
    elevatedSurface: Color(0xFF26211F),
    primaryText: Color(0xFFF3ECE1),
    secondaryText: Color(0xFFC2B9AB),
    mutedText: Color(0xFF8C8276),
    accent: Color(0xFFC97887),
    accentSubtle: Color(0x28C97887),
    onAccent: Color(0xFF1A1113),
    bronze: Color(0xFFC4A272),
    bronzeSubtle: Color(0x24C4A272),
    divider: Color(0xFF352F2C),
    cardBorder: Color(0xFF312B28),
    cardShadow: Color(0x40000000),
    error: Color(0xFFD47B7B),
    success: Color(0xFF7FA384),
    warning: Color(0xFFCFA668),
    selection: Color(0x38C97887),
    isDark: true,
  );

  static const light = MemoirColors(
    background: Color(0xFFF6F1E7),
    surface: Color(0xFFFDFBF6),
    elevatedSurface: Color(0xFFEDE6D8),
    primaryText: Color(0xFF26201D),
    secondaryText: Color(0xFF5D534B),
    mutedText: Color(0xFF887C71),
    accent: Color(0xFF6E2233),
    accentSubtle: Color(0x176E2233),
    onAccent: Color(0xFFFDFBF6),
    bronze: Color(0xFF966F42),
    bronzeSubtle: Color(0x1A966F42),
    divider: Color(0xFFDFD7C8),
    cardBorder: Color(0xFFE3DAC9),
    cardShadow: Color(0x1426201D),
    error: Color(0xFFA84242),
    success: Color(0xFF476D4D),
    warning: Color(0xFF9B6F32),
    selection: Color(0x2E6E2233),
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
    Color? onAccent,
    Color? bronze,
    Color? bronzeSubtle,
    Color? divider,
    Color? cardBorder,
    Color? cardShadow,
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
      onAccent: onAccent ?? this.onAccent,
      bronze: bronze ?? this.bronze,
      bronzeSubtle: bronzeSubtle ?? this.bronzeSubtle,
      divider: divider ?? this.divider,
      cardBorder: cardBorder ?? this.cardBorder,
      cardShadow: cardShadow ?? this.cardShadow,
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
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      bronze: Color.lerp(bronze, other.bronze, t)!,
      bronzeSubtle: Color.lerp(bronzeSubtle, other.bronzeSubtle, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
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
