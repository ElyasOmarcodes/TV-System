import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// The sign of the program: the letter س, whose teeth are the bars of a sound,
/// on the colours of the dawn.
class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 46, this.white = false});
  final double size;

  /// On silk: only the letter.
  final bool white;

  @override
  Widget build(BuildContext context) {
    final silk = Look.of(context).accent.silk;
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: white ? Colors.white.withValues(alpha: 0.2) : null,
        gradient: white ? null : LinearGradient(begin: Alignment.bottomLeft, end: Alignment.topRight, colors: silk),
        shape: Look.round(size * 0.34),
      ),
      child: CustomPaint(painter: const MarkPainter()),
    );
  }
}

class MarkPainter extends CustomPainter {
  const MarkPainter();

  /// On a square of 100: four bars, and the bowl that ends them.
  static void draw(Canvas canvas, double s, [Color color = Colors.white]) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.4 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final (x, top) in const [(79.0, 38.0), (64.5, 28.0), (50.0, 42.0)]) {
      canvas.drawLine(Offset(x * s, top * s), Offset(x * s, 56 * s), p);
    }
    canvas
      ..drawLine(Offset(79 * s, 56 * s), Offset(50 * s, 56 * s), p)
      ..drawPath(
          Path()
            ..moveTo(50 * s, 56 * s)
            ..cubicTo(50 * s, 80 * s, 21 * s, 80 * s, 21 * s, 54 * s),
          p)
      ..drawCircle(Offset(21 * s, 40.5 * s), 4.6 * s, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size.width / 100);

  @override
  bool shouldRepaint(MarkPainter old) => false;
}
