import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clip_sound.dart';
import '../core/said.dart';
import 'look.dart';

/// The words of a text and where they are in it.
List<TextRange> wordsIn(String text) => [for (final m in RegExp(r'\S+').allMatches(text)) TextRange(start: m.start, end: m.end)];

/// Lights the word that is heard. A drop of colour glides from word to word
/// behind the text; [builder] writes the text and is told which word is lit, to
/// give it the colour that is read on the drop. The text is [text], letter for
/// letter, in a [Text] or a [TextField].
class Lit extends StatefulWidget {
  const Lit({super.key, required this.sound, required this.seconds, required this.said, required this.text, required this.builder, this.touch = false, this.on = true});

  final ClipSound sound;
  final double seconds;

  /// What was heard, and when; null: not known yet.
  final ValueListenable<Said?> said;
  final String text;
  final Widget Function(BuildContext context, TextRange? now) builder;

  /// A word that is touched is heard from there.
  final bool touch;

  /// False: the sound that plays is another one.
  final bool on;

  @override
  State<Lit> createState() => _LitState();
}

class _LitState extends State<Lit> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
  final _text = GlobalKey();
  List<TextRange> _words = const [];
  List<Span> _spans = const [];
  int? _now;
  int? _before;

  @override
  void initState() {
    super.initState();
    _listen(widget);
  }

  bool _motion = false, _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = Look.of(context).motion;
    if (!_begun) _match(still: _begun = true);
  }

  void _listen(Lit w) {
    w.sound.addListener(_look);
    w.sound.where.addListener(_look);
    w.said.addListener(_match);
  }

  void _leave(Lit w) {
    w.sound.removeListener(_look);
    w.sound.where.removeListener(_look);
    w.said.removeListener(_match);
  }

  @override
  void didUpdateWidget(Lit old) {
    super.didUpdateWidget(old);
    if (old.sound != widget.sound || old.said != widget.said) {
      _leave(old);
      _listen(widget);
    }
    if (old.text != widget.text || old.said != widget.said) _match(still: true);
  }

  @override
  void dispose() {
    _leave(widget);
    _move.dispose();
    super.dispose();
  }

  void _match({bool still = false}) {
    _words = wordsIn(widget.text);
    _spans = widget.said.value?.when([for (final w in _words) w.textInside(widget.text)]) ?? const [];
    _look(still: still);
  }

  void _look({bool still = false}) {
    final s = widget.sound;
    final i = !widget.on || !s.playing || _spans.length != _words.length ? null : wordAt(_spans, s.at * widget.seconds);
    if (i == _now) return;
    _before = _now;
    _now = i;
    _motion ? _move.forward(from: 0) : _move.value = 1;
    if (!still) setState(() {});
  }

  /// Where the text is drawn, and what is under a place in it.
  (RenderBox, List<TextBox> Function(TextRange), TextPosition Function(Offset))? _drawn() {
    (RenderBox, List<TextBox> Function(TextRange), TextPosition Function(Offset))? found;
    void look(RenderObject o) {
      if (found != null) return;
      List<TextBox> boxes(TextRange r, List<TextBox> Function(TextSelection) of) => of(TextSelection(baseOffset: r.start, extentOffset: r.end));
      if (o is RenderEditable) {
        found = (o, (r) => boxes(r, o.getBoxesForSelection), (at) => o.getPositionForPoint(o.localToGlobal(at)));
      } else if (o is RenderParagraph && o.text.toPlainText().trim() == widget.text.trim()) {
        found = (o, (r) => boxes(r, o.getBoxesForSelection), o.getPositionForOffset);
      } else {
        o.visitChildren(look);
      }
    }

    if (_text.currentContext?.findRenderObject() case final o?) look(o);
    return found;
  }

  void _tap(TapUpDetails d) {
    final drawn = _drawn();
    if (drawn == null || _spans.length != _words.length || widget.seconds <= 0) return;
    final (box, _, position) = drawn;
    final at = position(box.globalToLocal(d.globalPosition)).offset;
    final i = _words.indexWhere((w) => at <= w.end);
    if (i >= 0) widget.sound.seek(math.max(0, _spans[i].from - 0.05) / widget.seconds);
  }

  @override
  Widget build(BuildContext context) {
    final i = _now;
    final child = CustomPaint(
      painter: _Drop(this, Look.of(context)),
      child: KeyedSubtree(key: _text, child: widget.builder(context, i == null || i >= _words.length ? null : _words[i])),
    );
    return widget.touch ? GestureDetector(behavior: HitTestBehavior.translucent, onTapUp: _tap, child: child) : child;
  }
}

class _Drop extends CustomPainter {
  _Drop(this.of, this.l) : super(repaint: of._move);
  final _LitState of;
  final Look l;

  @override
  void paint(Canvas canvas, Size size) {
    if (of._now == null && of._before == null) return;
    final drawn = of._drawn(), self = of.context.findRenderObject();
    if (drawn == null || self == null) return;
    final (box, boxes, _) = drawn;
    final move = box.getTransformTo(self);
    // One for every line a word stands on; they are not much larger than the letters.
    List<Rect> around(int? i) {
      if (i == null || i >= of._words.length) return const [];
      return [
        for (final b in boxes(of._words[i]))
          if (MatrixUtils.transformRect(move, b.toRect()) case final r) Rect.fromCenter(center: r.center, width: r.width + 7, height: math.min(r.height, r.height * 0.8 + 4)),
      ];
    }

    final from = around(of._before), to = around(of._now), t = Curves.easeOutCubic.transform(of._move.value);
    void drop(Rect r, double much) {
      final shape = RRect.fromRectAndRadius(r, Radius.circular(math.min(12, r.height * 0.32)));
      final a = l.accent.silk[1], b = l.accent.key;
      if (!l.dark) canvas.drawRRect(shape.shift(const Offset(0, 3)), Paint()..color = b.withValues(alpha: 0.16 * much)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawRRect(
        shape,
        Paint()..shader = ui.Gradient.linear(r.topRight, r.bottomLeft, l.dark ? [l.key.withValues(alpha: much), Color.lerp(l.key, Colors.white, 0.18)!.withValues(alpha: much)] : [a.withValues(alpha: much), b.withValues(alpha: much)]),
      );
    }

    if (from.length == 1 && to.length == 1 && (from.first.center.dy - to.first.center.dy).abs() < 6) {
      drop(Rect.lerp(from.first, to.first, t)!, 1); // along the line
      return;
    }
    if (t < 1) {
      for (final r in from) {
        drop(r, 1 - t);
      }
    }
    for (final r in to) {
      drop(Rect.fromCenter(center: r.center, width: r.width * (0.8 + 0.2 * t), height: r.height * (0.8 + 0.2 * t)), t);
    }
  }

  @override
  bool shouldRepaint(_Drop old) => true;
}
