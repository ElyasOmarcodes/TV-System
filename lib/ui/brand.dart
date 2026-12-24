import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const appName = 'غږلیک';
const appSlogan = 'هر غږ، سملاسي لیکنه';

/// The mark: a voice, and the line it becomes. The word being said is
/// saffron above and below.
///
/// [t] 0: only the voice, large and alone; 1: the finished mark. [beat]
/// lets the bars move with a sound.
class LogoPainter extends CustomPainter {
  const LogoPainter({this.t = 1, this.beat = 0, this.tile = true, this.color = Colors.white, this.dot = AppColors.saffron});

  final double t;
  final double beat;

  /// Draws the rounded lapis tile under it.
  final bool tile;
  final Color color;
  final Color dot;

  // From the right, as it is read.
  static const _voice = [0.15, 0.31, 0.21, 0.42, 0.19];
  static const _now = 3;
  // The words under it: (right end, length); the second is the one said now.
  static const _words = [(0.785, 0.315), (0.41, 0.195)];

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
    final rise = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    final cy = s * lerpDouble(0.5, 0.41, rise)!;
    final big = lerpDouble(1.18, 1, rise)!;
    final w = s * 0.082;
    final p = Paint();
    void bar(Offset at, double width, double height) => canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: width, height: height), Radius.circular(w / 2)), p);
    for (var i = 0; i < _voice.length; i++) {
      final swing = beat == 0 ? 1.0 : 1 + 0.32 * math.sin(beat * 2 * math.pi + i * 1.7) * lerpDouble(1, 0.35, rise)!;
      p.color = Color.lerp(color, dot, i == _now ? rise : 0)!;
      bar(Offset(s * (0.744 - i * 0.122), cy), w, math.max(w, s * _voice[i] * swing * big));
    }
    // Written from the right, a word after a word.
    for (var i = 0; i < _words.length; i++) {
      final k = Curves.easeOutCubic.transform(((t - 0.4 - i * 0.25) / 0.35).clamp(0.0, 1.0));
      if (k == 0) continue;
      final (right, len) = _words[i];
      final l = math.max(w, s * len * k);
      p.color = (i == 1 ? dot : color).withValues(alpha: math.min(1, k * 3));
      bar(Offset(s * right - l / 2, s * 0.735), l, w);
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
