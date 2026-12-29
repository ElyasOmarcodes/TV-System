import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import 'kit.dart';
import 'look.dart';
import 'words.dart';

/// How near the goal is, as a ring.
class Ring extends StatelessWidget {
  const Ring(this.part, {super.key, required this.child, this.size = 128, this.thick = 13, this.colors, this.track});
  final double part;
  final double size;
  final double thick;
  final Widget child;
  final List<Color>? colors;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: part.clamp(0.0, 1.0)),
      duration: Duration(milliseconds: l.motion ? 1200 : 0),
      curve: Curves.easeOutQuart,
      builder: (context, v, child) => CustomPaint(painter: _RingPainter(v, thick, colors ?? [l.accent.silk[3], l.accent.silk[2], l.accent.silk[1]], track ?? l.sunk), child: child),
      child: SizedBox.square(dimension: size, child: Center(child: Padding(padding: EdgeInsets.all(thick + 6), child: FittedBox(fit: BoxFit.scaleDown, child: child)))),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.part, this.thick, this.colors, this.track);
  final double part;
  final double thick;
  final List<Color> colors;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = (size.shortestSide - thick) / 2;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = thick;
    canvas.drawCircle(c, r, p..color = track);
    if (part <= 0) return;
    // The way people here read: from the top to the left.
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..scale(-1, 1)
      ..rotate(-math.pi / 2);
    p.shader = SweepGradient(colors: [colors.first, ...colors, colors.first], stops: [0, for (var i = 0; i < colors.length; i++) 0.02 + 0.9 * i / math.max(1, colors.length - 1), 1])
        .createShader(Rect.fromCircle(center: Offset.zero, radius: r));
    canvas
      ..drawArc(Rect.fromCircle(center: Offset.zero, radius: r), 0, math.max(0.02, part * 2 * math.pi), false, p)
      ..restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.part != part || old.colors != colors || old.track != track;
}

/// Minutes on each of the last days. The newest day is where reading ends;
/// touching a day tells its number.
class DaysChart extends StatefulWidget {
  const DaysChart(this.parts, {super.key, this.days = 7, this.tall = 150});

  /// Name, colour and thirty numbers each; they stand on each other.
  final List<(String, Color, List<double>)> parts;
  final int days;
  final double tall;

  @override
  State<DaysChart> createState() => _DaysChartState();
}

class _DaysChartState extends State<DaysChart> {
  int? _at;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), n = widget.days;
    double of(List<double> v, int back) => back < v.length ? v[v.length - 1 - back] : 0;
    final sums = [for (var i = 0; i < n; i++) widget.parts.fold(0.0, (a, p) => a + of(p.$3, i))];
    final most = math.max(1.0, sums.reduce(math.max));
    final now = DateTime.now(), at = _at ?? 0;
    final day = now.subtract(Duration(days: at));
    final name = at == 0 ? 'نن' : (at == 1 ? 'پرون' : (n > 7 ? digits('${day.month}/${day.day}') : weekdays[day.weekday - 1]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 14, runSpacing: 4, children: [
        Text.rich(TextSpan(children: [TextSpan(text: '$name: ', style: l.small.copyWith(fontSize: 14.5)), TextSpan(text: sums[at] == 0 ? 'هېڅ' : minutes(sums[at]), style: l.title)])),
        if (widget.parts.length > 1)
          Wrap(spacing: 12, children: [
            for (final p in widget.parts)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: p.$2, borderRadius: BorderRadius.circular(3.5))),
                const SizedBox(width: 6),
                Text(p.$1, style: l.small),
              ]),
          ]),
      ]),
      const SizedBox(height: 12),
      SizedBox(
        height: widget.tall,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(n),
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: l.motion ? 900 : 0),
          curve: Curves.easeOutQuart,
          builder: (context, grown, _) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = n - 1; i >= 0; i--)
              Expanded(
                child: Semantics(
                  label: i == 0 ? 'نن ${minutes(sums[i])}' : '${digits(i)} ورځې مخکې ${minutes(sums[i])}',
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _at = i),
                    onExit: (_) => setState(() => _at = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _at = i),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: n > 7 ? 1 : 5),
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Expanded(
                            child: Stack(alignment: Alignment.bottomCenter, children: [
                              if (n <= 7 || i == at) DecoratedBox(decoration: BoxDecoration(color: l.sunk.withValues(alpha: i == at ? 1 : 0.55), borderRadius: BorderRadius.circular(n > 7 ? 5 : 12)), child: const SizedBox.expand()),
                              if (sums[i] > 0)
                                FractionallySizedBox(
                                  heightFactor: math.max(0.05, sums[i] / most) * grown,
                                  widthFactor: 1,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(n > 7 ? 5 : 12),
                                    child: Column(verticalDirection: VerticalDirection.up, children: [
                                      for (final (k, p) in widget.parts.indexed)
                                        if (of(p.$3, i) > 0) ...[
                                          if (k > 0 && widget.parts.take(k).any((q) => of(q.$3, i) > 0)) SizedBox(height: 2, child: ColoredBox(color: l.card)),
                                          Expanded(flex: math.max(1, (of(p.$3, i) * 1000).round()), child: ColoredBox(color: p.$2, child: const SizedBox.expand())),
                                        ],
                                    ]),
                                  ),
                                ),
                            ]),
                          ),
                          if (n <= 7) ...[
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(i == 0 ? 'نن' : weekdays[now.subtract(Duration(days: i)).weekday - 1],
                                  maxLines: 1, style: l.small.copyWith(fontSize: 11.5, color: i == at ? l.ink : l.dim, fontWeight: i == at ? FontWeight.w600 : null)),
                            ),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    ]);
  }
}

/// Parts of a whole, side by side, each with its name and number.
class Shares extends StatelessWidget {
  const Shares(this.parts, {super.key, required this.write});
  final List<(String, Color, double)> parts;
  final String Function(double) write;

  static Shares tongues(Look l, Told t) =>
      Shares([for (final e in languages.entries) if ((t.langs[e.key] ?? 0) > 0) (e.value, l.tongue(e.key), t.langs[e.key]!)], write: howLong);

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), all = parts.fold(0.0, (a, p) => a + p.$3);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: l.motion ? 900 : 0),
        curve: Curves.easeOutQuart,
        builder: (context, grown, child) => Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, child: FractionallySizedBox(widthFactor: math.max(0.02, grown), child: child)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox(
            height: 18,
            child: Row(children: [
              for (final (i, p) in parts.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(flex: math.max(1, (1000 * p.$3 / math.max(all, 1e-9)).round()), child: ColoredBox(color: p.$2, child: const SizedBox.expand())),
              ],
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
      for (final p in parts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: p.$2, borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 10),
            Expanded(child: Text(p.$1, style: l.body.copyWith(height: 1.4))),
            Text(write(p.$3), style: l.label),
            SizedBox(width: 50, child: Text('${digits(percent(p.$3, all))}٪', textAlign: TextAlign.end, style: l.small)),
          ]),
        ),
    ]);
  }
}

/// One number and what it says.
class Stat extends StatelessWidget {
  const Stat(this.icon, this.tone, this.name, this.value, {super.key, this.onTap, this.more});
  final IconData icon;
  final Tone tone;
  final String name;
  final Widget value;
  final String? more;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Leaf(
      onTap: onTap,
      round: 26,
      pad: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: ShapeDecoration(color: tone.veil(l), shape: Look.round(12)),
            child: Icon(icon, size: 19, color: tone.word(l)),
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(name, maxLines: 2, style: l.small.copyWith(height: 1.3))),
        ]),
        const SizedBox(height: 10),
        FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
        if (more != null) Text(more!, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small),
      ]),
    );
  }
}

/// Wrong words in a hundred after each training, for one language: lower is
/// better.
class Way extends StatefulWidget {
  const Way(this.points, {super.key, required this.color});
  final List<(DateTime, double)> points;
  final Color color;

  @override
  State<Way> createState() => _WayState();
}

class _WayState extends State<Way> {
  int? _at;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = widget.points, at = (_at ?? p.length - 1).clamp(0, p.length - 1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text.rich(TextSpan(children: [
        TextSpan(text: '${date(p[at].$1)}: ', style: l.small.copyWith(fontSize: 14.5)),
        TextSpan(text: 'په سلو کې ${howMany(p[at].$2)} غلطې', style: l.title),
      ])),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, box) {
        void touch(double dx) => setState(() => _at = ((1 - dx / box.maxWidth) * (p.length - 1)).round());
        return MouseRegion(
          onHover: (e) => touch(e.localPosition.dx),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => touch(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => touch(d.localPosition.dx),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: l.motion ? 1100 : 0),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) => CustomPaint(size: Size(box.maxWidth, 120), painter: _WayPainter([for (final q in p) q.$2], at, t, widget.color, l)),
            ),
          ),
        );
      }),
    ]);
  }
}

class _WayPainter extends CustomPainter {
  const _WayPainter(this.v, this.at, this.t, this.color, this.l);
  final List<double> v;
  final int at;
  final double t;
  final Color color;
  final Look l;

  @override
  void paint(Canvas canvas, Size size) {
    final low = v.reduce(math.min), high = v.reduce(math.max), room = math.max(1.0, high - low);
    // Time runs from right to left, as everything here is read.
    Offset place(int i) => Offset(size.width - 10 - (size.width - 20) * (v.length == 1 ? 0.5 : i / (v.length - 1)), 14 + (size.height - 28) * (high - v[i]) / room);
    canvas.drawLine(Offset(0, size.height - 2), Offset(size.width, size.height - 2), Paint()..color = l.line);
    final path = Path()..moveTo(place(0).dx, place(0).dy);
    for (var i = 1; i < v.length; i++) {
      final a = place(i - 1), b = place(i), m = (a.dx + b.dx) / 2;
      path.cubicTo(m, a.dy, m, b.dy, b.dx, b.dy);
    }
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(size.width * (1 - t), 0, size.width, size.height))
      ..drawPath(
          Path.from(path)
            ..lineTo(place(v.length - 1).dx, size.height - 2)
            ..lineTo(place(0).dx, size.height - 2)
            ..close(),
          Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)]).createShader(Offset.zero & size))
      ..drawPath(path, Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round);
    for (var i = 0; i < v.length; i++) {
      canvas
        ..drawCircle(place(i), i == at ? 8 : 5.5, Paint()..color = l.card)
        ..drawCircle(place(i), i == at ? 6 : 3.8, Paint()..color = color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WayPainter old) => old.at != at || old.t != t || old.v.length != v.length || old.l != l;
}
