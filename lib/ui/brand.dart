import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const appName = 'غږلیک';
const appSlogan = 'هر غږ، سملاسي لیکنه';

/// The mark: bars of a voice that lie down and become lines of writing,
/// with the dot of «غ» in saffron.
///
/// [t] 0: only the voice, 1: the finished mark. [beat] lets the bars move
/// with a sound while it is still a voice.
class LogoPainter extends CustomPainter {
  const LogoPainter({this.t = 1, this.beat = 0, this.tile = true, this.color = Colors.white, this.dot = AppColors.saffron});

  final double t;
  final double beat;

  /// Draws the rounded lapis tile under it.
  final bool tile;
  final Color color;
  final Color dot;

  // Bars from the right (writing goes right to left): height as voice.
  static const _voice = [0.34, 0.66, 0.46, 0.24];
  // The same four as lines: (right end, y, length).
  static const _lines = [(0.78, 0.40, 0.30), (0.78, 0.535, 0.56), (0.78, 0.67, 0.44), (0.40, 0.40, 0.18)];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    if (tile) {
      final r = RRect.fromRectAndRadius(Offset.zero & Size(s, s), Radius.circular(s * 0.27));
      canvas.drawRRect(
        r,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF3F61F2), AppColors.lapis, AppColors.lapisDeep],
            stops: [0, 0.45, 1],
          ).createShader(Offset.zero & Size(s, s)),
      );
    }
    final p = Paint()..color = color;
    final w = s * 0.082;
    for (var i = 0; i < 4; i++) {
      // One after the other, from the right.
      final k = Curves.easeInOutCubic.transform(((t * 1.6) - i * 0.2).clamp(0.0, 1.0));
      final swing = 1 + 0.35 * math.sin(beat * 2 * math.pi + i * 1.7) * (1 - k);
      final x = s * (0.71 - i * 0.14);
      final h = s * _voice[i] * swing;
      final (right, y, len) = _lines[i];
      final cx = lerpDouble(x, s * (right - len / 2), k)!;
      final cy = lerpDouble(s * 0.53, s * y, k)!;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(-math.pi / 2 * k);
      final length = lerpDouble(h, s * len, k)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: length), Radius.circular(w / 2)),
        p,
      );
      canvas.restore();
    }
    // The dot falls onto the first line at the end.
    final d = ((t - 0.62) / 0.38).clamp(0.0, 1.0);
    if (d > 0) {
      final y = lerpDouble(0.02, 0.255, Curves.bounceOut.transform(d))!;
      canvas.drawCircle(Offset(s * 0.63, s * y), s * 0.062 * math.min(1, d * 4), Paint()..color = dot);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) => old.t != t || old.beat != beat || old.color != color || old.tile != tile;
}

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const LogoPainter());
}
