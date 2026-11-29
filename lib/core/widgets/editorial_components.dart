import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

/// Editorial page header with Lora display title, optional bronze eyebrow or intro, and actions.
class EditorialPageHeader extends StatelessWidget {
  const EditorialPageHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? eyebrow;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null && eyebrow!.trim().isNotEmpty) ...[
                Text(
                  eyebrow!.toUpperCase(),
                  style: MemoirTypography.eyebrow(color: colors.bronze),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                title,
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 30,
                  weight: 500,
                  height: 1.2,
                  letterSpacing: -0.4,
                ),
              ),
              if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  style: MemoirTypography.sans(
                    color: colors.secondaryText,
                    size: 14,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 12),
          trailing!,
        ],
      ],
    );
  }
}

/// Small-caps section rule header with an optional trailing editorial link/button.
class EditorialSectionHeader extends StatelessWidget {
  const EditorialSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.icon,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13.5, color: colors.bronze),
          const SizedBox(width: 7),
        ],
        Text(
          title.toUpperCase(),
          style: MemoirTypography.eyebrow(color: colors.bronze),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 0.8,
            color: colors.divider.withValues(alpha: 0.7),
          ),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(width: 10),
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(MemoirLayout.radiusXs),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                actionLabel!,
                style: MemoirTypography.sans(
                  color: colors.primaryText,
                  size: 12.5,
                  weight: 600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Restrained parchment/folio card with hairline border, subtle shadow, and zero flashiness.
class EditorialCard extends StatelessWidget {
  const EditorialCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.highlighted = false,
    this.tintColor,
    this.borderColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final bool highlighted;
  final Color? tintColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final bg = tintColor ?? colors.surface;
    final border = borderColor ??
        (highlighted ? colors.accent.withValues(alpha: 0.45) : colors.cardBorder);

    final box = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
        border: Border.all(color: border, width: highlighted ? 1.1 : 0.9),
        boxShadow: [
          BoxShadow(
            color: colors.cardShadow,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
    return box;
  }
}

/// Compact editorial filter or tag chip supporting burgundy or bronze tone.
class EditorialChip extends StatelessWidget {
  const EditorialChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onRemove,
    this.useBronze = false,
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final bool useBronze;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final isAndroidDark = colors.isDark &&
        Theme.of(context).platform == TargetPlatform.android;
    final toneColor = useBronze ? colors.bronze : colors.accent;
    final toneBg = isAndroidDark
        ? const Color(0xFF2A3E4B)
        : (useBronze ? colors.bronzeSubtle : colors.accentSubtle);
    final activeTextColor = isAndroidDark
        ? const Color(0xFFF7FBFD)
        : (colors.isDark ? toneColor : colors.primaryText);
    final inactiveTextColor =
        isAndroidDark ? const Color(0xFF93AAB8) : colors.secondaryText;

    return Material(
      color: selected
          ? toneBg
          : (isAndroidDark ? const Color(0xFF171E24) : colors.surface),
      borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 9 : 12,
            vertical: compact ? 4 : 6,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
            border: Border.all(
              color: selected
                  ? (isAndroidDark
                      ? const Color(0xFF8FB6C8)
                      : toneColor.withValues(alpha: 0.85))
                  : colors.cardBorder,
              width: selected ? 1.15 : 0.9,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: compact ? 12 : 13.5,
                  color: selected ? activeTextColor : inactiveTextColor,
                ),
                SizedBox(width: compact ? 4 : 6),
              ],
              Text(
                label,
                style: MemoirTypography.sans(
                  color: selected ? activeTextColor : inactiveTextColor,
                  size: compact ? 11.5 : 12.5,
                  weight: selected ? 600 : 500,
                ),
              ),
              if (onRemove != null) ...[
                const SizedBox(width: 5),
                GestureDetector(
                  onTap: onRemove,
                  child: Icon(
                    Icons.close,
                    size: compact ? 12 : 13,
                    color: selected ? toneColor : colors.mutedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Editorial progress rule for goals and milestones.
class EditorialProgressBar extends StatelessWidget {
  const EditorialProgressBar({
    super.key,
    required this.percent,
    this.height = 5,
    this.useBronze = false,
  });

  final int percent;
  final double height;
  final bool useBronze;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final clamped = percent.clamp(0, 100) / 100.0;
    final fill = useBronze ? colors.bronze : colors.accent;

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: height,
        width: double.infinity,
        color: colors.elevatedSurface,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: clamped,
          child: Container(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}

/// Restrained empty state without oversized illustrations.
class EditorialEmptyState extends StatelessWidget {
  const EditorialEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 20,
                  weight: 500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 13.5,
                  height: 1.55,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: onAction,
                  icon: Icon(actionIcon ?? Icons.add, size: 15),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
