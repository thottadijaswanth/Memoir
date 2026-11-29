import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';

/// Subtle hairline divider tailored to MEMOIR's dark charcoal and paper surfaces.
class MemoirDivider extends StatelessWidget {
  const MemoirDivider({
    super.key,
    this.verticalMargin = 0,
    this.opacity = 0.65,
  });

  final double verticalMargin;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final color = context.memoirColors.divider.withValues(alpha: opacity);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalMargin),
      child: Divider(
        height: 1,
        thickness: 1,
        color: color,
      ),
    );
  }
}
