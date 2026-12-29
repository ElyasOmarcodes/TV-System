import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/clip_sound.dart';
import '../core/wave.dart';
import 'kit.dart';
import 'look.dart';
import 'motion.dart';
import 'scope.dart';
import 'words.dart';

/// The mark that turns from play to pause.
class PlayKey extends StatelessWidget {
  const PlayKey({super.key, required this.playing, required this.onTap, this.size = 64, this.loading = false, this.tone});
  final bool playing;
  final VoidCallback? onTap;
  final double size;
  final bool loading;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), a = tone?.light ?? l.accent.silk[2], b = tone?.deep ?? l.accent.silk[1];
    return Press(
      label: playing ? 'ودروئ' : 'واورئ',
      onTap: loading ? null : onTap,
      deep: 0.08,
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [a, b]),
          shape: Look.round(size * 0.4),
          shadows: l.shade(b, 0.8),
        ),
        child: Center(
          child: loading
              ? SizedBox.square(dimension: size * 0.36, child: const CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
              : TweenAnimationBuilder<double>(
                  tween: Tween(end: playing ? 1 : 0),
                  duration: Duration(milliseconds: l.motion ? 240 : 0),
                  builder: (context, t, _) => AnimatedIcon(icon: AnimatedIcons.play_pause, progress: AlwaysStoppedAnimation(t), size: size * 0.52, color: tone?.on ?? Colors.white),
                ),
        ),
      ),
    );
  }
}

/// A clip: see where somebody speaks, touch that place to hear it, slowly and
/// again and again. With [cut] its ends can be drawn in.
class Listen extends StatefulWidget {
  const Listen(this.sound, {super.key, required this.seconds, this.flac, this.loading = false, this.cut});

  final ClipSound sound;
  final double seconds;
  final Uint8List? flac;
  final bool loading;

  /// From and to, 0 to 1.
  final ValueNotifier<(double, double)>? cut;

  @override
  State<Listen> createState() => _ListenState();
}

class _ListenState extends State<Listen> {
  static const _bars = 72;
  late List<double>? _wave = _read();

  List<double>? _read() => widget.flac == null ? null : waveOf(widget.flac!, bars: _bars);

  @override
  void didUpdateWidget(Listen old) {
    super.didUpdateWidget(old);
    if (!identical(old.flac, widget.flac)) _wave = _read();
  }

  int? _held;

  void _touch(double dx, double wide, {bool down = false}) {
    final at = (dx / wide).clamp(0.0, 1.0);
    final cut = widget.cut;
    if (cut == null) {
      widget.sound.seek(math.min(at, 0.995));
      return;
    }
    final (a, b) = cut.value;
    if (down) _held = (at - a).abs() <= (at - b).abs() ? 0 : 1;
    final least = math.min(1.0, 1.05 / math.max(widget.seconds, 0.1));
    cut.value = _held == 0 ? (math.min(at, b - least).clamp(0.0, 1.0), b) : (a, math.max(at, a + least).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), s = widget.sound, keep = Scope.of(context).teacher.keep;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(
        builder: (context, box) => Semantics(
          label: 'د غږ څپې، ${digits(widget.seconds.round())} ثانیې',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _wave == null ? null : (d) => _touch(d.localPosition.dx, box.maxWidth, down: true),
            onHorizontalDragStart: _wave == null ? null : (d) => _touch(d.localPosition.dx, box.maxWidth, down: true),
            onHorizontalDragUpdate: _wave == null ? null : (d) => _touch(d.localPosition.dx, box.maxWidth),
            child: ListenableBuilder(
              listenable: Listenable.merge([s, s.where, widget.cut]),
              builder: (context, _) => TweenAnimationBuilder<double>(
                key: ValueKey(_wave.hashCode),
                tween: Tween(begin: 0, end: _wave == null ? 0 : 1),
                duration: Duration(milliseconds: l.motion ? 520 : 0),
                curve: Curves.easeOutBack,
                builder: (context, grown, _) => CustomPaint(size: Size(box.maxWidth, 92), painter: _WavePainter(_wave, s.at, grown, widget.cut?.value, l)),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      ListenableBuilder(
        listenable: s,
        builder: (context, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Dot(Icons.repeat_rounded,
                tip: s.loop ? 'مه یې تکراروئ' : 'تکرار یې کړئ',
                size: 44,
                ground: s.loop ? l.key.withValues(alpha: 0.16) : l.sunk,
                color: s.loop ? l.key : l.dim,
                onTap: () => s.setLoop(keep.loop.value = !s.loop)),
            Dot(Icons.fast_rewind_rounded, tip: 'دوه ثانیې شاته', size: 44, ground: l.sunk, color: l.ink, onTap: () => s.skip(-2)),
            PlayKey(playing: s.playing, loading: widget.loading, onTap: s.toggle),
            Dot(Icons.fast_forward_rounded, tip: 'دوه ثانیې مخته', size: 44, ground: l.sunk, color: l.ink, onTap: () => s.skip(2)),
            Tooltip(
              message: 'چټکتیا',
              child: Press(
                label: 'چټکتیا ${digits(s.speed)}',
                deep: 0.08,
                onTap: () {
                  const all = ClipSound.speeds;
                  s.setSpeed(keep.speed.value = all[(all.indexOf(s.speed) + 1) % all.length]);
                },
                child: Container(
                  width: 52,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: s.speed == 1 ? l.sunk : l.key.withValues(alpha: 0.16), shape: Look.round(17)),
                  child: ExcludeSemantics(child: Text('${digits(s.speed == s.speed.roundToDouble() ? s.speed.round() : s.speed)}×', textScaler: TextScaler.noScaling, style: l.label.copyWith(color: s.speed == 1 ? l.dim : l.key))),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.wave, this.at, this.grown, this.cut, this.l);
  final List<double>? wave;
  final double at;
  final double grown;
  final (double, double)? cut;
  final Look l;

  @override
  void paint(Canvas canvas, Size size) {
    final w = wave, mid = size.height / 2;
    final n = w == null ? 72 : w.length, step = size.width / n;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.min(step * 0.58, 5);
    final done = LinearGradient(colors: [l.accent.silk[2], l.accent.silk[1], l.accent.key]).createShader(Offset.zero & size);
    final (a, b) = cut ?? (0.0, 1.0);
    if (cut != null) {
      final r = RRect.fromRectAndRadius(Rect.fromLTRB(a * size.width, 0, b * size.width, size.height), const Radius.circular(16));
      canvas.drawRRect(r, Paint()..color = l.key.withValues(alpha: l.dark ? 0.16 : 0.09));
    }
    for (var i = 0; i < n; i++) {
      final x = (i + 0.5) * step, part = x / size.width;
      final h = math.max(1.5, (w == null ? 0.05 : w[i]) * (mid - 8) * grown);
      final out = part < a || part > b, past = part <= at && w != null && !out;
      p
        ..shader = past ? done : null
        ..color = past ? Colors.black : l.faint.withValues(alpha: out ? 0.18 : (l.dark ? 0.42 : 0.38));
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), p);
    }
    if (w != null && at > 0 && at < 1) {
      final x = at * size.width;
      canvas
        ..drawLine(Offset(x, 6), Offset(x, size.height - 6), Paint()
          ..color = l.key
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round)
        ..drawCircle(Offset(x, 6), 4.5, Paint()..color = l.key);
    }
    if (cut != null) {
      for (final e in [a, b]) {
        final x = (e * size.width).clamp(5.0, size.width - 5);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, mid), width: 10, height: size.height), const Radius.circular(5)), Paint()..color = l.key)
          ..drawLine(Offset(x, mid - 8), Offset(x, mid + 8), Paint()
            ..color = l.onKey
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round);
      }
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.at != at || old.grown != grown || !identical(old.wave, wave) || old.cut != cut || old.l != l;
}

/// Coloured bars that dance while something is heard.
class Dancing extends StatefulWidget {
  const Dancing({super.key, required this.on, this.color, this.size = 22});
  final bool on;
  final Color? color;
  final double size;

  @override
  State<Dancing> createState() => _DancingState();
}

class _DancingState extends State<Dancing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  void _set() => widget.on && Look.of(context).motion ? _c.repeat() : _c.stop();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _set();
  }

  @override
  void didUpdateWidget(Dancing old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _set();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(widget.size), painter: _DancePainter(_c, widget.color ?? Look.of(context).key));
}

class _DancePainter extends CustomPainter {
  _DancePainter(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.width * 0.14;
    for (var i = 0; i < 4; i++) {
      final h = size.height * (0.16 + 0.26 * (0.5 + 0.5 * math.sin(t.value * 2 * math.pi + i * 1.7)));
      final x = size.width * (0.14 + 0.24 * i);
      canvas.drawLine(Offset(x, size.height / 2 - h), Offset(x, size.height / 2 + h), p);
    }
  }

  @override
  bool shouldRepaint(_DancePainter old) => old.color != color;
}
