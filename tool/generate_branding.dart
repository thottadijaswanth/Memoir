import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Generates MEMOIR's Cream & Navy brand mark, Android mipmaps,
/// and multi-resolution Windows ICO icon.
void main() {
  const size = 512;
  final master = _renderIcon(size);

  Directory('assets/branding').createSync(recursive: true);
  File('assets/branding/memoir_mark.png').writeAsBytesSync(
    img.encodePng(master),
  );

  // Android launcher mipmaps
  final androidSizes = <String, int>{
    'mipmap-mdpi': 48,
    'mipmap-hdpi': 72,
    'mipmap-xhdpi': 96,
    'mipmap-xxhdpi': 144,
    'mipmap-xxxhdpi': 192,
  };
  for (final entry in androidSizes.entries) {
    final resized = img.copyResize(
      master,
      width: entry.value,
      height: entry.value,
      interpolation: img.Interpolation.average,
    );
    final outDir = Directory('android/app/src/main/res/${entry.key}');
    outDir.createSync(recursive: true);
    File('${outDir.path}/ic_launcher.png').writeAsBytesSync(
      img.encodePng(resized),
    );
  }

  // Windows multi-resolution ICO (16, 32, 48, 64, 128, 256)
  final icoSizes = [16, 32, 48, 64, 128, 256];
  final pngFrames = <Uint8List>[];
  for (final s in icoSizes) {
    final resized = img.copyResize(
      master,
      width: s,
      height: s,
      interpolation: img.Interpolation.average,
    );
    pngFrames.add(Uint8List.fromList(img.encodePng(resized)));
  }
  File('windows/runner/resources/app_icon.ico').writeAsBytesSync(
    _encodeIco(icoSizes, pngFrames),
  );

  stdout.writeln('Generated MEMOIR branding assets successfully.');
}

img.Image _renderIcon(int size) {
  final canvas = img.Image(width: size, height: size, numChannels: 4);

  // MEMOIR Cream & Navy brand identity
  // Navy #082052 tile background
  final bg = img.ColorRgba8(0x08, 0x20, 0x52, 0xFF);
  // Warm Cream border
  final border = img.ColorRgba8(0xD8, 0xCE, 0xBC, 0xFF);
  // Cream #F8F0E5 for M strokes
  final cream = img.ColorRgba8(0xF8, 0xF0, 0xE5, 0xFF);
  // Warm cream-gold accent for diary icon and dot
  final accent = img.ColorRgba8(0xC8, 0xB8, 0x9A, 0xFF);

  // Rounded squircle background (Navy tile)
  final radius = size * 0.22;
  final pad = size * 0.04;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final dist = _roundedRectSdf(
        x + 0.5, y + 0.5,
        pad, pad, size - pad, size - pad, radius,
      );
      if (dist <= -1.0) {
        canvas.setPixel(x, y, bg);
      } else if (dist < 1.0) {
        final alpha = ((1.0 - (dist + 1.0) / 2.0) * 255).round().clamp(0, 255);
        canvas.setPixelRgba(x, y, 0x08, 0x20, 0x52, alpha);
      } else {
        canvas.setPixelRgba(x, y, 0, 0, 0, 0);
      }

      // Subtle hairline inner rim in cream
      if (dist >= -4.5 && dist <= -1.2) {
        _blendPixel(canvas, x, y, border, 0.55);
      }
    }
  }

  // — Calligraphic M from pen nib —
  final stroke = size * 0.036;
  final nibTipX = size * 0.19;
  final nibTipY = size * 0.74;

  // Nib detail
  _drawThickSegment(canvas, size * 0.14, size * 0.68, nibTipX, nibTipY, stroke * 0.65, cream);
  _drawThickSegment(canvas, size * 0.24, size * 0.68, nibTipX, nibTipY, stroke * 0.65, cream);
  _drawThickSegment(canvas, size * 0.155, size * 0.70, size * 0.225, size * 0.70, stroke * 0.4, cream);

  // M strokes: left peak → valley → right peak
  final mLeftPeakX = size * 0.19;
  final mLeftPeakY = size * 0.28;
  final mValleyX = size * 0.50;
  final mValleyY = size * 0.52;
  final mRightPeakX = size * 0.78;
  final mRightPeakY = size * 0.28;
  final mRightEndY = size * 0.68;

  _drawThickSegment(canvas, nibTipX, nibTipY, mLeftPeakX, mLeftPeakY, stroke, cream);
  _drawThickSegment(canvas, mLeftPeakX, mLeftPeakY, mValleyX, mValleyY, stroke, cream);
  _drawThickSegment(canvas, mValleyX, mValleyY, mRightPeakX, mRightPeakY, stroke, cream);
  _drawThickSegment(canvas, mRightPeakX, mRightPeakY, mRightPeakX, mRightEndY, stroke, cream);

  // — Locked diary icon at bottom-right —
  final dL = size * 0.62;
  final dT = size * 0.57;
  final dR = size * 0.86;
  final dB = size * 0.76;
  _drawRectOutline(canvas, dL, dT, dR, dB, stroke * 0.5, accent);

  // Heart inside diary
  _drawFilledCircle(canvas, dL + (dR - dL) * 0.40, dT + (dB - dT) * 0.52, size * 0.022, accent);

  // Padlock body
  _drawRectOutline(canvas, dR - size * 0.09, dT - size * 0.05, dR + size * 0.01, dT + size * 0.00, stroke * 0.45, accent);
  // Padlock shackle arc (simple two lines)
  _drawThickSegment(canvas, dR - size * 0.085, dT - size * 0.04, dR - size * 0.085, dT - size * 0.085, stroke * 0.4, accent);
  _drawThickSegment(canvas, dR - size * 0.015, dT - size * 0.04, dR - size * 0.015, dT - size * 0.085, stroke * 0.4, accent);
  _drawThickSegment(canvas, dR - size * 0.085, dT - size * 0.085, dR - size * 0.015, dT - size * 0.085, stroke * 0.4, accent);

  // — Accent dot above M left peak —
  _drawFilledCircle(canvas, mLeftPeakX, mLeftPeakY - size * 0.09, size * 0.034, accent);

  return canvas;
}

double _roundedRectSdf(
  double px,
  double py,
  double left,
  double top,
  double right,
  double bottom,
  double r,
) {
  final cx = (left + right) / 2;
  final cy = (top + bottom) / 2;
  final hx = (right - left) / 2 - r;
  final hy = (bottom - top) / 2 - r;
  final dx = (px - cx).abs() - hx;
  final dy = (py - cy).abs() - hy;
  final outside = math.sqrt(math.max(dx, 0) * math.max(dx, 0) +
      math.max(dy, 0) * math.max(dy, 0));
  final inside = math.min(math.max(dx, dy), 0.0);
  return outside + inside - r;
}

void _drawThickSegment(
  img.Image imgCanvas,
  double x1,
  double y1,
  double x2,
  double y2,
  double thickness,
  img.Color color,
) {
  final r = thickness / 2;
  final minX = (math.min(x1, x2) - r - 2).floor().clamp(0, imgCanvas.width - 1);
  final maxX = (math.max(x1, x2) + r + 2).ceil().clamp(0, imgCanvas.width - 1);
  final minY = (math.min(y1, y2) - r - 2).floor().clamp(0, imgCanvas.height - 1);
  final maxY = (math.max(y1, y2) + r + 2).ceil().clamp(0, imgCanvas.height - 1);

  final vx = x2 - x1;
  final vy = y2 - y1;
  final lenSq = vx * vx + vy * vy;

  for (var y = minY; y <= maxY; y++) {
    for (var x = minX; x <= maxX; x++) {
      final px = x + 0.5;
      final py = y + 0.5;
      var t = lenSq == 0 ? 0.0 : ((px - x1) * vx + (py - y1) * vy) / lenSq;
      t = t.clamp(0.0, 1.0);
      final projX = x1 + t * vx;
      final projY = y1 + t * vy;
      final dist = math.sqrt((px - projX) * (px - projX) + (py - projY) * (py - projY));
      final cov = (r + 0.7 - dist).clamp(0.0, 1.0);
      if (cov > 0) {
        _blendPixel(imgCanvas, x, y, color, cov);
      }
    }
  }
}

void _drawRectOutline(
  img.Image imgCanvas,
  double left,
  double top,
  double right,
  double bottom,
  double thickness,
  img.Color color,
) {
  _drawThickSegment(imgCanvas, left, top, right, top, thickness, color);
  _drawThickSegment(imgCanvas, right, top, right, bottom, thickness, color);
  _drawThickSegment(imgCanvas, right, bottom, left, bottom, thickness, color);
  _drawThickSegment(imgCanvas, left, bottom, left, top, thickness, color);
}

void _drawFilledCircle(
  img.Image imgCanvas,
  double cx,
  double cy,
  double r,
  img.Color color,
) {
  final minX = (cx - r - 2).floor().clamp(0, imgCanvas.width - 1);
  final maxX = (cx + r + 2).ceil().clamp(0, imgCanvas.width - 1);
  final minY = (cy - r - 2).floor().clamp(0, imgCanvas.height - 1);
  final maxY = (cy + r + 2).ceil().clamp(0, imgCanvas.height - 1);
  for (var y = minY; y <= maxY; y++) {
    for (var x = minX; x <= maxX; x++) {
      final dx = (x + 0.5) - cx;
      final dy = (y + 0.5) - cy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final cov = (r + 0.7 - dist).clamp(0.0, 1.0);
      if (cov > 0) {
        _blendPixel(imgCanvas, x, y, color, cov);
      }
    }
  }
}

void _blendPixel(img.Image canvas, int x, int y, img.Color fg, double alpha) {
  final dst = canvas.getPixel(x, y);
  final inv = 1.0 - alpha;
  final r = (fg.r * alpha + dst.r * inv).round().clamp(0, 255);
  final g = (fg.g * alpha + dst.g * inv).round().clamp(0, 255);
  final b = (fg.b * alpha + dst.b * inv).round().clamp(0, 255);
  final a = math.max(dst.a.toInt(), (alpha * 255).round()).clamp(0, 255);
  canvas.setPixelRgba(x, y, r, g, b, a);
}

Uint8List _encodeIco(List<int> sizes, List<Uint8List> pngFrames) {
  final count = sizes.length;
  final headerSize = 6 + count * 16;
  var totalBytes = headerSize;
  for (final frame in pngFrames) {
    totalBytes += frame.length;
  }

  final buffer = ByteData(totalBytes);
  // ICONDIR
  buffer.setUint16(0, 0, Endian.little);
  buffer.setUint16(2, 1, Endian.little);
  buffer.setUint16(4, count, Endian.little);

  var offset = headerSize;
  final out = Uint8List.view(buffer.buffer);
  for (var i = 0; i < count; i++) {
    final s = sizes[i];
    final dirOffset = 6 + i * 16;
    buffer.setUint8(dirOffset + 0, s >= 256 ? 0 : s);
    buffer.setUint8(dirOffset + 1, s >= 256 ? 0 : s);
    buffer.setUint8(dirOffset + 2, 0);
    buffer.setUint8(dirOffset + 3, 0);
    buffer.setUint16(dirOffset + 4, 1, Endian.little);
    buffer.setUint16(dirOffset + 6, 32, Endian.little);
    buffer.setUint32(dirOffset + 8, pngFrames[i].length, Endian.little);
    buffer.setUint32(dirOffset + 12, offset, Endian.little);
    out.setRange(offset, offset + pngFrames[i].length, pngFrames[i]);
    offset += pngFrames[i].length;
  }
  return out;
}
