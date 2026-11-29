import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

enum MemoirStatusTone { neutral, accent, success, warning, error }

/// Quiet inline indicator for autosave and sync states.
class MemoirStatusPill extends StatelessWidget {
  const MemoirStatusPill({
    super.key,
    required this.label,
    this.icon,
    this.tone = MemoirStatusTone.neutral,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final MemoirStatusTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final foreground = switch (tone) {
      MemoirStatusTone.neutral => colors.mutedText,
      MemoirStatusTone.accent => colors.accent,
      MemoirStatusTone.success => colors.success,
      MemoirStatusTone.warning => colors.warning,
      MemoirStatusTone.error => colors.error,
    };

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13.5, color: foreground),
          const SizedBox(width: 6),
        ] else ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: foreground,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
        ],
        Text(
          label,
          style: MemoirTypography.sans(
            color: foreground,
            size: 12,
            weight: 500,
          ),
        ),
      ],
    );

    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: child,
      );
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: child,
      ),
    );
  }
}
