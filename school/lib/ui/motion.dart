import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Comes up softly, one after another: [i] is its place in the row.
class Rise extends StatefulWidget {
  const Rise(this.i, {super.key, required this.child});
  final int i;
  final Widget child;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(milliseconds: 320 + 40 * math.min(widget.i, _many)));
  late final _t = CurvedAnimation(parent: _c, curve: Interval(math.min(widget.i, _many) * 40 / _c.duration!.inMilliseconds, 1, curve: Curves.easeOutCubic));
  static const _many = 6;
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    Look.of(context).motion && widget.i <= _many ? _c.forward() : _c.value = 1;
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        child: widget.child,
        // Moved, not faded: to fade, each card would be drawn apart and laid over.
        builder: (context, child) => Transform.translate(offset: Offset(0, 22 * (1 - _t.value)), child: child),
      );
}

/// Anything that can be tapped: it gives way under the finger and springs back.
class Press extends StatefulWidget {
  const Press({super.key, required this.onTap, required this.child, this.onLongPress, this.label, this.deep = 0.035, this.shape});

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String? label;
  final double deep;

  /// Of the ring that shows where the keyboard is.
  final ShapeBorder? shape;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this);
  bool _over = false, _focus = false;

  void _to(double v) {
    if (!Look.of(context).motion) return;
    _c.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 520, damping: 22), _c.value, v, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _over = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: on ? (_) => _to(1) : null,
          onTapUp: on ? (_) => _to(0) : null,
          onTapCancel: on ? () => _to(0) : null,
          onTap: on
              ? () {
                  HapticFeedback.selectionClick();
                  widget.onTap!();
                }
              : null,
          onLongPress: widget.onLongPress,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) => Transform.scale(scale: 1 - widget.deep * _c.value, child: child),
            child: AnimatedSlide(
              offset: Offset(0, _over && on && Look.of(context).motion ? -0.012 : 0),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: _focus
                  ? DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: ShapeDecoration(shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Look.of(context).key, width: 2.5))),
                      child: widget.child,
                    )
                  : widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A number that runs to where it belongs.
class Count extends StatelessWidget {
  const Count(this.value, {super.key, required this.write, this.style});
  final double value;
  final String Function(double) write;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: Look.of(context).motion ? 0 : value, end: value),
        duration: Look.of(context).motion ? const Duration(milliseconds: 900) : Duration.zero,
        curve: Curves.easeOutQuart,
        builder: (context, v, _) => Text(write(v), maxLines: 1, style: style),
      );
}

/// Changes softly from one thing to another; [child] needs a key.
class Swap extends StatelessWidget {
  const Swap(this.child, {super.key, this.up = 0.12, this.align = Alignment.center});
  final Widget child;
  final double up;
  final AlignmentGeometry align;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Duration(milliseconds: Look.of(context).motion ? 220 : 0),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (now, before) => Stack(alignment: align, children: [...before, ?now]),
        transitionBuilder: (child, t) => FadeTransition(
          opacity: t,
          child: SlideTransition(position: Tween(begin: Offset(0, up), end: Offset.zero).animate(t), child: child),
        ),
        child: child,
      );
}

/// Grows softly with what is in it.
class Grow extends StatelessWidget {
  const Grow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Look.of(context).motion
      ? AnimatedSize(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic, alignment: Alignment.topCenter, child: child)
      : child;
}

// ---------------------------------------------------------------- light and colour
Future<ui.FragmentProgram>? _silk, _orb;

/// Draws a shader again and again while it is [awake], some times a
/// second. Everything on the page is drawn with it each time, so what rests
/// must not move.
abstract class _Flow extends StatefulWidget {
  const _Flow({super.key});
}

abstract class _FlowState<T extends _Flow> extends State<T> {
  ui.FragmentShader? shader;
  final time = ValueNotifier<double>(0);

  /// Not a ticker: that would have the whole page drawn anew sixty or more
  /// times a second, though the silk moves only [_often] times.
  Timer? _timer;
  static const _often = 25;

  Future<ui.FragmentProgram> get program;
  bool awake(Look l);

  /// It stands still while a finger moves something: all strength is for that.
  bool get gives => true;

  @override
  void initState() {
    super.initState();
    _Touch.watch();
    program.then((p) {
      if (mounted) setState(() => shader = p.fragmentShader());
    }, onError: (Object e) => debugPrint('no shader: $e')); // the plain colours stay
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn();
  }

  @override
  void didUpdateWidget(T old) {
    super.didUpdateWidget(old);
    _turn();
  }

  void _turn() {
    // Under another page nothing moves.
    final on = awake(Look.of(context)) && TickerMode.valuesOf(context).enabled;
    if (on) _timer ??= Timer.periodic(const Duration(milliseconds: 1000 ~/ _often), (_) => _tick());
    if (!on) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _tick() {
    if (!SchedulerBinding.instance.framesEnabled || (gives && _Touch.lately)) return;
    time.value += 1 / _often;
  }

  @override
  void dispose() {
    _timer?.cancel();
    time.dispose();
    shader?.dispose();
    super.dispose();
  }
}

/// When a finger or the wheel last moved something.
abstract final class _Touch {
  static final _since = Stopwatch();
  static bool _on = false;

  static void watch() {
    if (_on) return;
    _on = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is PointerHoverEvent) return;
      _since
        ..reset()
        ..start();
    });
  }

  /// A list runs on for a while after the finger has left it.
  static bool get lately => _since.isRunning && _since.elapsedMilliseconds < 900;
}

/// Flowing silk in the four [colors]; what stands on it is white.
class Silk extends _Flow {
  const Silk({super.key, required this.colors, this.child, this.shape});
  final List<Color> colors;
  final Widget? child;
  final ShapeBorder? shape;

  @override
  State<Silk> createState() => _SilkState();
}

class _SilkState extends _FlowState<Silk> {
  @override
  Future<ui.FragmentProgram> get program => _silk ??= ui.FragmentProgram.fromAsset('shaders/silk.frag');

  @override
  bool awake(Look l) => l.flow;

  @override
  Widget build(BuildContext context) {
    final shape = widget.shape;
    if (!awake(Look.of(context))) {
      return CustomPaint(painter: _StillSilk(shader, widget.colors, shape, Directionality.of(context), () => mounted ? setState(() {}) : null), child: widget.child);
    }
    final paint = RepaintBoundary(child: CustomPaint(painter: _SilkPainter(shader, time, widget.colors), isComplex: true, child: widget.child));
    return shape == null ? paint : ClipPath(clipper: ShapeBorderClipper(shape: shape, textDirection: Directionality.of(context)), child: paint);
  }
}

void _silkInto(Canvas canvas, Size size, ui.FragmentShader? shader, List<Color> colors, double time) {
  final p = Paint();
  if (shader case final s?) {
    s
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, time + 7);
    for (final (i, c) in colors.indexed) {
      _color(s, 3 + 4 * i, c);
    }
    p.shader = s;
  } else {
    p.shader = ui.Gradient.linear(size.topRight(Offset.zero), size.bottomLeft(Offset.zero), colors, const [0, 0.4, 0.75, 1]);
  }
  canvas.drawRect(Offset.zero & size, p);
}

/// Silk that rests: the shader paints one small picture, and from then on only
/// that picture is shown.
class _StillSilk extends CustomPainter {
  _StillSilk(this.shader, this.colors, this.shape, this.way, this.ready) : _have = _pictures.length;
  final ui.FragmentShader? shader;
  final List<Color> colors;
  final ShapeBorder? shape;
  final TextDirection way;
  final VoidCallback ready;
  final int _have;

  static final _pictures = <(int, int, int), ui.Image?>{};

  ui.Image? _picture(Size size, ui.FragmentShader s) {
    final k = math.min(1.0, 420 / size.longestSide), w = (size.width * k).ceil(), h = (size.height * k).ceil();
    final key = (w, h, Object.hashAll(colors));
    if (_pictures.containsKey(key)) return _pictures[key];
    if (_pictures.length > 24) _pictures.clear(); // a window that is being drawn larger
    _pictures[key] = null;
    final r = ui.PictureRecorder();
    _silkInto(Canvas(r), Size(w.toDouble(), h.toDouble()), s, colors, 0);
    final drawn = r.endRecording();
    drawn.toImage(w, h).then((i) {
      _pictures[key] = i;
      ready();
    }, onError: (Object e) {
      debugPrint('silk: $e');
    }).whenComplete(drawn.dispose);
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = Offset.zero & size, i = shader == null ? null : _picture(size, shader!), p = Paint();
    p.shader = i == null
        ? ui.Gradient.linear(size.topRight(Offset.zero), size.bottomLeft(Offset.zero), colors, const [0, 0.4, 0.75, 1])
        : ui.ImageShader(i, TileMode.clamp, TileMode.clamp, (Matrix4.diagonal3Values(size.width / i.width, size.height / i.height, 1)).storage, filterQuality: FilterQuality.medium);
    shape == null ? canvas.drawRect(box, p) : canvas.drawPath(shape!.getOuterPath(box, textDirection: way), p);
  }

  @override
  bool shouldRepaint(_StillSilk old) => old.shader != shader || old.colors != colors || old.shape != shape || old._have != _pictures.length;
}

void _color(ui.FragmentShader s, int at, Color c) => s
  ..setFloat(at, c.r)
  ..setFloat(at + 1, c.g)
  ..setFloat(at + 2, c.b)
  ..setFloat(at + 3, c.a);

class _SilkPainter extends CustomPainter {
  _SilkPainter(this.shader, this.time, this.colors) : super(repaint: time);
  final ui.FragmentShader? shader;
  final ValueNotifier<double> time;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) => size.isEmpty ? null : _silkInto(canvas, size, shader, colors, time.value);

  @override
  bool shouldRepaint(_SilkPainter old) => old.shader != shader || old.colors != colors;
}

/// The drop that listens. [level] is how loud it is, 0 to 1.
class Orb extends _Flow {
  const Orb({super.key, required this.colors, this.level = 0, this.size = 220, this.child});
  final List<Color> colors;
  final double level;
  final double size;
  final Widget? child;

  @override
  State<Orb> createState() => _OrbState();
}

class _OrbState extends _FlowState<Orb> {
  @override
  Future<ui.FragmentProgram> get program => _orb ??= ui.FragmentProgram.fromAsset('shaders/orb.frag');

  /// It moves while it listens.
  @override
  bool awake(Look l) => l.motion && (l.flow || widget.level > 0);

  @override
  bool get gives => widget.level <= 0;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: widget.level),
          duration: const Duration(milliseconds: 140),
          builder: (context, level, child) => CustomPaint(painter: _OrbPainter(shader, time, widget.colors, level), child: child),
          child: Center(child: widget.child),
        ),
      );
}

class _OrbPainter extends CustomPainter {
  _OrbPainter(this.shader, this.time, this.colors, this.level) : super(repaint: time);
  final ui.FragmentShader? shader;
  final ValueNotifier<double> time;
  final List<Color> colors;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    if (shader case final s?) {
      s
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, time.value)
        ..setFloat(3, level);
      _color(s, 4, colors[0]);
      _color(s, 8, colors[1]);
      _color(s, 12, colors[2]);
      canvas.drawRect(Offset.zero & size, p..shader = s);
    } else {
      final c = size.center(Offset.zero), r = size.shortestSide / 4;
      canvas.drawCircle(c, r * (1.2 + 0.6 * level), p..color = colors[1].withValues(alpha: 0.2));
      canvas.drawCircle(c, r, p..shader = ui.Gradient.linear(c.translate(r, -r), c.translate(-r, r), colors.take(3).toList(), const [0, 0.5, 1]));
    }
  }

  @override
  bool shouldRepaint(_OrbPainter old) => old.shader != shader || old.level != level || old.colors != colors;
}

// ---------------------------------------------------------------- joy
/// Coloured paper falls when something is finished.
void party(BuildContext context) {
  final l = Look.of(context);
  if (!l.motion) return;
  HapticFeedback.mediumImpact();
  final over = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry e;
  e = OverlayEntry(builder: (_) => IgnorePointer(child: _Party(onDone: () => e.remove())));
  over.insert(e);
}

class _Party extends StatefulWidget {
  const _Party({required this.onDone});
  final VoidCallback onDone;

  @override
  State<_Party> createState() => _PartyState();
}

class _PartyState extends State<_Party> with SingleTickerProviderStateMixin {
  static const _colors = [Tone.rose, Tone.amber, Tone.sea, Tone.sky, Tone.violet, Tone.leaf];
  final _rng = math.Random();
  late final _bits = [
    for (var i = 0; i < 90; i++)
      (
        side: i.isEven ? 0.0 : 1.0,
        go: Offset((_rng.nextDouble() * 0.75 + 0.12), -(_rng.nextDouble() * 1.05 + 0.55)),
        size: 5.0 + _rng.nextDouble() * 7,
        spin: (_rng.nextDouble() - 0.5) * 16,
        color: _colors[i % _colors.length].light,
        round: i % 3 == 0,
        late: _rng.nextDouble() * 0.12,
      ),
  ];
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.infinite, painter: _PartyPainter(_c, _bits));
}

class _PartyPainter extends CustomPainter {
  _PartyPainter(this.t, this.bits) : super(repaint: t);
  final Animation<double> t;
  final List<({double side, Offset go, double size, double spin, Color color, bool round, double late})> bits;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    for (final b in bits) {
      final s = (t.value - b.late) * 2.6;
      if (s <= 0) continue;
      final x = b.side == 0 ? b.go.dx * s * 0.7 : 1 - b.go.dx * s * 0.7;
      final y = 0.86 + b.go.dy * s * 0.95 + 0.62 * s * s;
      p.color = b.color.withValues(alpha: (1.5 - 1.5 * math.max(0, t.value - 0.55) / 0.45).clamp(0.0, 1.0));
      canvas
        ..save()
        ..translate(x * size.width, y * size.height)
        ..rotate(b.spin * s);
      final flat = b.size * (0.35 + 0.65 * math.cos(b.spin * s * 1.7).abs());
      b.round
          ? canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: b.size, height: flat), p)
          : canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: b.size * 1.3, height: flat), const Radius.circular(2)), p);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PartyPainter old) => false;
}
