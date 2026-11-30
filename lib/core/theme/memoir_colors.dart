import 'package:material_ui/material_ui.dart';

/// Semantic color tokens for MEMOIR 2.0's Cream & Navy brand identity:
/// - Cream:  #F8F0E5  (warm parchment — backgrounds, text-on-navy)
/// - Navy:   #082052  (deep ink — primary text, buttons, accents)
/// Light theme: warm cream surfaces, navy typography & actions.
/// Dark theme:  deep navy surfaces, cream typography & warm accent.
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

  /// Muted blue accent (#7FA6B8) for interactive accents, progress fills, and borders.
  final Color accent;
  final Color accentSubtle;
  final Color onAccent;

  /// Deep editorial contrast secondary accent (#2A3E4B light, #D6E6EF dark).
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
    // Deep navy surfaces — rich, not pure black
    background: Color(0xFF06122E),
    surface: Color(0xFF0C1E44),
    elevatedSurface: Color(0xFF132554),
    // Cream text hierarchy
    primaryText: Color(0xFFF8F0E5),
    secondaryText: Color(0xFFD4C9B5),
    mutedText: Color(0xFF9A8E7A),
    // Warm cream-gold accent for interactive elements
    accent: Color(0xFFC8B89A),
    accentSubtle: Color(0x20C8B89A),
    onAccent: Color(0xFF06122E),
    // Editorial contrast pair
    bronze: Color(0xFFF8F0E5),
    bronzeSubtle: Color(0x20F8F0E5),
    // Navy-toned borders and dividers
    divider: Color(0xFF1A3060),
    cardBorder: Color(0xFF1E3870),
    cardShadow: Color(0x60000010),
    error: Color(0xFFD98282),
    success: Color(0xFF7FB09B),
    warning: Color(0xFFD0AC72),
    selection: Color(0x40C8B89A),
    isDark: true,
  );

  static const light = MemoirColors(
    // Warm cream surfaces
    background: Color(0xFFF8F0E5),
    surface: Color(0xFFFAF4EC),
    elevatedSurface: Color(0xFFEDE3D4),
    // Navy text hierarchy
    primaryText: Color(0xFF082052),
    secondaryText: Color(0xFF2A3A6B),
    mutedText: Color(0xFF5A6A99),
    // Navy as primary interactive accent
    accent: Color(0xFF082052),
    accentSubtle: Color(0xFFD6E0F5),
    onAccent: Color(0xFFF8F0E5),
    // Editorial contrast pair
    bronze: Color(0xFF082052),
    bronzeSubtle: Color(0xFFD6E0F5),
    // Warm neutral borders and dividers
    divider: Color(0xFFDDD5C5),
    cardBorder: Color(0xFFD8CEBC),
    cardShadow: Color(0x14082052),
    error: Color(0xFFB54A4A),
    success: Color(0xFF3A7055),
    warning: Color(0xFF9C7030),
    selection: Color(0x38082052),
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
