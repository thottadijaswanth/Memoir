import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

/// Minimal architectural brand mark for MEMOIR, painted cleanly at any scale.
class MemoirLogo extends StatelessWidget {
  const MemoirLogo({
    super.key,
    this.size = 44,
    this.showWordmark = false,
    this.subtitle,
  });

  final double size;
  final bool showWordmark;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final frameColor =
        colors.isDark ? const Color(0xFF2A3E4B) : const Color(0xFFD6E6EF);
    final borderColor = colors.accent.withValues(alpha: 0.65);
    final strokeColor =
        colors.isDark ? const Color(0xFFF7FBFD) : const Color(0xFF2A3E4B);
    final spineColor =
        colors.isDark ? const Color(0xFFD6E6EF) : const Color(0xFF7FA6B8);
    final accentColor =
        colors.isDark ? const Color(0xFF7FA6B8) : const Color(0xFF2A3E4B);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size.square(size),
          painter: _MemoirMarkPainter(
            strokeColor: strokeColor,
            spineColor: spineColor,
            accentColor: accentColor,
            frameColor: frameColor,
            borderColor: borderColor,
          ),
        ),
        if (showWordmark) ...[
          const SizedBox(height: 16),
          Text(
            'MEMOIR',
            style: MemoirTypography.serif(
              color: colors.primaryText,
              size: 24,
              weight: 500,
              letterSpacing: 3.2,
            ),
          ),
        ],
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: MemoirTypography.sans(
              color: colors.mutedText,
              size: 13.5,
              weight: 400,
            ),
          ),
        ],
      ],
    );
  }
}

class _MemoirMarkPainter extends CustomPainter {
  const _MemoirMarkPainter({
    required this.strokeColor,
    required this.spineColor,
    required this.accentColor,
    required this.frameColor,
    required this.borderColor,
  });

  final Color strokeColor;
  final Color spineColor;
  final Color accentColor;
  final Color frameColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.24),
    );
    canvas.drawRRect(bgRect, Paint()..color = frameColor);
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final mainPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.055
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final leftX = w * 0.28;
    final rightX = w * 0.72;
    final topY = h * 0.34;
    final bottomY = h * 0.73;
    final cx = w * 0.5;
    final cy = h * 0.55;

    final path = Path()
      ..moveTo(leftX, bottomY)
      ..lineTo(leftX, topY)
      ..lineTo(cx, cy)
      ..lineTo(rightX, topY)
      ..lineTo(rightX, bottomY);
    canvas.drawPath(path, mainPaint);

    canvas.drawLine(
      Offset(cx, cy + w * 0.02),
      Offset(cx, bottomY),
      Paint()
        ..color = spineColor
        ..strokeWidth = w * 0.036
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(
      Offset(cx, h * 0.27),
      w * 0.042,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _MemoirMarkPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.frameColor != frameColor;
  }
}
