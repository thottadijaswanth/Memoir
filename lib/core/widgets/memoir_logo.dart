import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_typography.dart';

/// MEMOIR brand mark — Cream & Navy identity.
/// Concept: calligraphic M drawn from a fountain pen nib,
/// with a small locked-diary motif, echoing the logo reference.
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

    // Light: Cream bg tile, Navy strokes. Dark: Navy bg tile, Cream strokes.
    final tileColor = colors.isDark
        ? const Color(0xFF082052) // navy tile on dark
        : const Color(0xFFF8F0E5); // cream tile on light
    final strokeColor = colors.isDark
        ? const Color(0xFFF8F0E5) // cream strokes on dark
        : const Color(0xFF082052); // navy strokes on light
    final accentColor = colors.isDark
        ? const Color(0xFFC8B89A) // warm cream-gold accent on dark
        : const Color(0xFF082052); // navy accent on light
    final borderColor = colors.isDark
        ? const Color(0xFF1E3870) // subtle navy border on dark
        : const Color(0xFFD8CEBC); // warm cream border on light

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size.square(size),
          painter: _MemoirMarkPainter(
            tileColor: tileColor,
            strokeColor: strokeColor,
            accentColor: accentColor,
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

/// Paints the MEMOIR mark:
/// - Rounded-square tile (Cream on light, Navy on dark)
/// - Calligraphic M strokes originating from a pen-nib point at bottom-left
/// - Small locked-diary icon at bottom-right
/// - Accent dot above the M apex
class _MemoirMarkPainter extends CustomPainter {
  const _MemoirMarkPainter({
    required this.tileColor,
    required this.strokeColor,
    required this.accentColor,
    required this.borderColor,
  });

  final Color tileColor;
  final Color strokeColor;
  final Color accentColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // — Background tile —
    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(w * 0.22),
    );
    canvas.drawRRect(bgRect, Paint()..color = tileColor);
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.025,
    );

    final sw = w * 0.058; // main stroke width
    final mainPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // — Pen-nib origin at bottom-left —
    // The M strokes start at the nib tip
    final nibTip = Offset(w * 0.19, h * 0.74);
    final nibLeft = Offset(w * 0.14, h * 0.68);
    final nibRight = Offset(w * 0.24, h * 0.68);
    final nibPath = Path()
      ..moveTo(nibLeft.dx, nibLeft.dy)
      ..lineTo(nibTip.dx, nibTip.dy)
      ..lineTo(nibRight.dx, nibRight.dy);
    canvas.drawPath(nibPath, mainPaint..strokeWidth = sw * 0.75);

    // Cross-hatching on nib
    canvas.drawLine(
      Offset(w * 0.16, h * 0.70),
      Offset(w * 0.22, h * 0.70),
      Paint()
        ..color = strokeColor
        ..strokeWidth = sw * 0.4
        ..strokeCap = StrokeCap.round,
    );

    // — Calligraphic M from nib —
    // Left upstroke from nib → left peak → valley centre → right peak → right downstroke
    final mLeft = Offset(w * 0.19, h * 0.74); // = nib tip (start)
    final mLeftPeak = Offset(w * 0.19, h * 0.28); // left peak
    final mValley = Offset(w * 0.50, h * 0.52); // centre valley
    final mRightPeak = Offset(w * 0.78, h * 0.28); // right peak
    final mRight = Offset(w * 0.78, h * 0.68); // right end

    final mPath = Path()
      ..moveTo(mLeft.dx, mLeft.dy)
      ..lineTo(mLeftPeak.dx, mLeftPeak.dy)
      ..quadraticBezierTo(
        w * 0.345, h * 0.42,
        mValley.dx, mValley.dy,
      )
      ..quadraticBezierTo(
        w * 0.645, h * 0.42,
        mRightPeak.dx, mRightPeak.dy,
      )
      ..lineTo(mRight.dx, mRight.dy);
    canvas.drawPath(
      mPath,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // — Locked diary icon at bottom-right corner of M —
    final diaryL = w * 0.62;
    final diaryT = h * 0.56;
    final diaryW = w * 0.24;
    final diaryH = h * 0.20;
    final diaryRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(diaryL, diaryT, diaryW, diaryH),
      Radius.circular(w * 0.03),
    );
    canvas.drawRRect(
      diaryRect,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.55
        ..strokeCap = StrokeCap.round,
    );

    // Heart inside diary
    final hCx = diaryL + diaryW * 0.42;
    final hCy = diaryT + diaryH * 0.5;
    final hR = w * 0.025;
    final heartPath = Path();
    heartPath.moveTo(hCx, hCy + hR * 1.1);
    heartPath.cubicTo(hCx - hR * 2, hCy - hR * 0.5, hCx - hR * 2, hCy - hR * 2, hCx, hCy - hR);
    heartPath.cubicTo(hCx + hR * 2, hCy - hR * 2, hCx + hR * 2, hCy - hR * 0.5, hCx, hCy + hR * 1.1);
    canvas.drawPath(
      heartPath,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.fill,
    );

    // Padlock on top-right edge of diary
    final lockCx = diaryL + diaryW - w * 0.005;
    final lockCy = diaryT - h * 0.01;
    final lockBody = Rect.fromCenter(
      center: Offset(lockCx, lockCy + h * 0.025),
      width: w * 0.065,
      height: h * 0.05,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(lockBody, Radius.circular(w * 0.015)),
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.fill,
    );
    // Shackle arc
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(lockCx, lockCy + h * 0.012),
        width: w * 0.05,
        height: h * 0.04,
      ),
      3.14159, // π — start from bottom-left
      3.14159, // π — sweep to bottom-right (top arc)
      false,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.55
        ..strokeCap = StrokeCap.round,
    );

    // — Accent dot above the M left peak —
    canvas.drawCircle(
      Offset(mLeftPeak.dx, mLeftPeak.dy - w * 0.08),
      w * 0.038,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _MemoirMarkPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.tileColor != tileColor ||
        oldDelegate.accentColor != accentColor;
  }
}

