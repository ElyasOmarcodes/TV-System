import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/wave.dart';
import 'look.dart';
import 'words.dart';

// ---------------------------------------------------------------- pressing
enum KeyKind { main, yes, no, plain, onBoard }

/// A button with a body, like the key of a piano: it goes down when it is
/// pressed, so nobody has to wonder what can be pressed here.
class KeyButton extends StatefulWidget {
  const KeyButton(this.label, {super.key, this.icon, required this.onPressed, this.kind = KeyKind.main, this.busy = false, this.tall = 52, this.bare = false});

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final KeyKind kind;
  final bool busy;
  final double tall;

  /// Only the picture; the label is read aloud and shown to a resting mouse.
  final bool bare;

  @override
  State<KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<KeyButton> {
  bool _down = false;
  bool _seen = false;

  static const _depth = 4.0;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final on = widget.onPressed != null && !widget.busy;
    final (Color face, Color side, Color ink) = switch (widget.kind) {
      KeyKind.main => (Look.marigold, Look.marigoldDeep, Look.onMarigold),
      KeyKind.yes => (const Color(0xFF18804F), const Color(0xFF0C5432), Colors.white),
      KeyKind.no => (c.paper, c.dark ? const Color(0xFF6E3630) : const Color(0xFFE0B4AE), c.no),
      KeyKind.plain => (c.paper, c.line, c.ink),
      KeyKind.onBoard => (Look.boardLine, const Color(0xFF0A2A1F), Look.chalk),
    };
    final rim = widget.kind == KeyKind.plain || widget.kind == KeyKind.no;
    final low = _down || !on;
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      excludeSemantics: true,
      onTap: on ? widget.onPressed : null,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowFocusHighlight: (v) => setState(() => _seen = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: on ? (_) => setState(() => _down = true) : null,
          onTapUp: on ? (_) => setState(() => _down = false) : null,
          onTapCancel: on ? () => setState(() => _down = false) : null,
          onTap: on ? widget.onPressed : null,
          child: Opacity(
            opacity: widget.onPressed == null ? 0.45 : 1,
            child: SizedBox(
              height: widget.tall + _depth,
              child: Stack(children: [
                Positioned.fill(top: _depth, child: DecoratedBox(decoration: BoxDecoration(color: side, borderRadius: BorderRadius.circular(10)))),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 70),
                  left: 0,
                  right: 0,
                  top: low ? _depth : 0,
                  height: widget.tall,
                  child: Container(
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(horizontal: widget.bare ? 0 : 12),
                    decoration: BoxDecoration(
                      color: face,
                      borderRadius: BorderRadius.circular(10),
                      border: _seen ? Border.all(color: c.ink, width: 2.5) : (rim ? Border.all(color: side, width: 1.5) : null),
                    ),
                    child: widget.busy
                        ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 3, color: ink))
                        : widget.bare
                            ? Icon(widget.icon, size: 30, color: ink)
                            : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (widget.icon != null) ...[Icon(widget.icon, size: 23, color: ink), const SizedBox(width: 9)],
                              Text(widget.label, maxLines: 1, style: Look.title(16.5, color: ink, height: 1.5)),
                            ]),
                          ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- surfaces
/// A sheet of paper with an edge; no shadows.
class Leaf extends StatelessWidget {
  const Leaf({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.line, width: 1.5));
    final inside = Padding(padding: padding, child: child);
    return Material(
      color: color ?? c.paper,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? inside : InkWell(onTap: onTap, child: inside),
    );
  }
}

/// The green board: what matters now, in one sentence, and the one button
/// that does it.
class Blackboard extends StatelessWidget {
  const Blackboard({super.key, this.above, required this.say, this.more, this.action, this.top = 0});

  final Widget? above;
  final String say;
  final String? more;
  final Widget? action;
  final double top;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: Look.board, border: Border(bottom: BorderSide(color: Look.marigold, width: 5))),
        padding: EdgeInsets.fromLTRB(20, 14 + top, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (above != null) ...[above!, const SizedBox(height: 18)],
              Text(say, style: Look.title(23, color: Look.chalk, weight: FontWeight.w800, height: 1.6)),
              if (more != null) ...[const SizedBox(height: 4), Text(more!, style: Look.text(17, color: Look.chalkDim))],
              if (action != null) ...[const SizedBox(height: 16), action!],
            ]),
          ),
        ),
      );
}

/// The mark of the program: a voice on the board.
class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 40, this.onBoard = false});
  final double size;
  final bool onBoard;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MarkPainter(onBoard));
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.onBoard);
  final bool onBoard;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (!onBoard) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.22)), Paint()..color = Look.board);
    }
    final bar = Paint()
      ..color = Look.marigold
      ..strokeWidth = s * 0.085
      ..strokeCap = StrokeCap.round;
    const tall = [0.14, 0.34, 0.5, 0.26, 0.4, 0.16];
    for (var i = 0; i < tall.length; i++) {
      final x = s * (0.2 + 0.12 * i);
      canvas.drawLine(Offset(x, s * (0.43 - tall[i] / 2)), Offset(x, s * (0.43 + tall[i] / 2)), bar);
    }
    canvas.drawLine(
        Offset(s * 0.18, s * 0.82),
        Offset(s * 0.82, s * 0.82),
        Paint()
          ..color = Look.chalk
          ..strokeWidth = s * 0.055
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.onBoard != onBoard;
}

/// One thing that can be opened: a picture, its name, one line about it.
class Entry extends StatelessWidget {
  const Entry(this.icon, this.title, this.text, {super.key, required this.onTap, this.trailing, this.below, this.busy = false});

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? below;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Leaf(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      onTap: busy ? null : onTap,
      child: Row(children: [
        SizedBox.square(
          dimension: 32,
          child: busy ? const Padding(padding: EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 3)) : Icon(icon, size: 30, color: c.dark ? Look.marigold : Look.board),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: Look.title(16.5, color: c.ink)),
            Text(text, style: Look.text(15.5, color: c.dim, height: 1.5)),
            if (below != null) ...[const SizedBox(height: 8), below!],
          ]),
        ),
        const SizedBox(width: 8),
        trailing ?? Icon(Icons.chevron_right_rounded, color: c.dim),
      ]),
    );
  }
}

/// A heading above a group.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Row(children: [Expanded(child: Text(text, style: Look.title(15.5, color: Look.of(context).ink))), ?trailing]),
      );
}

/// A small word about something, in the colour of what it means.
class Stamp extends StatelessWidget {
  const Stamp(this.text, {super.key, this.icon, this.color});
  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final k = color ?? Look.of(context).dim;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: k.withValues(alpha: 0.55), width: 1.2)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 15, color: k), const SizedBox(width: 5)],
        Flexible(child: Text(text, style: Look.text(14.5, color: k, weight: FontWeight.w700, height: 1.5))),
      ]),
    );
  }
}

/// The first letter of somebody's name.
class Initial extends StatelessWidget {
  const Initial(this.name, {super.key, this.on = true});
  final String name;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: on ? Look.board : c.line, borderRadius: BorderRadius.circular(8)),
      child: Text(name.characters.firstOrNull ?? '؟', style: Look.title(19, color: on ? Look.chalk : c.dim, height: 1.4)),
    );
  }
}

/// How far something is, as a bar.
class Measure extends StatelessWidget {
  const Measure(this.part, {super.key, this.tall = 10, this.color});

  /// 0 to 1; null: nobody knows, it moves.
  final double? part;
  final double tall;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(value: part, minHeight: tall, color: color ?? Look.marigoldDeep, backgroundColor: Look.of(context).line),
      );
}

// ---------------------------------------------------------------- the exercise book
/// Paper with lines, as in an exercise book, for what is read and written.
class Lined extends StatelessWidget {
  const Lined({super.key, required this.child, this.ltr = false});

  final Widget child;
  final bool ltr;

  static const double size = 21;
  static const double line = 44;
  static final style = Look.text(size, height: line / size);
  static const strut = StrutStyle(fontFamily: 'Naskh', fontSize: size, height: line / size, forceStrutHeight: true);

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    // The lines are as far apart as the text, however large it is set.
    final tall = MediaQuery.textScalerOf(context).scale(size) * line / size;
    return CustomPaint(
      painter: _LinesPainter(c.rule, c.margin, tall, ltr),
      child: Padding(padding: EdgeInsets.fromLTRB(ltr ? 34 : 14, 4, ltr ? 14 : 34, 14), child: child),
    );
  }
}

class _LinesPainter extends CustomPainter {
  const _LinesPainter(this.rule, this.margin, this.tall, this.ltr);
  final Color rule;
  final Color margin;
  final double tall;
  final bool ltr;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = rule
      ..strokeWidth = 1.2;
    for (var y = 4 + tall * 0.86; y < size.height; y += tall) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    final x = ltr ? 24.0 : size.width - 24;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), p..color = margin);
  }

  @override
  bool shouldRepaint(_LinesPainter old) => old.rule != rule || old.tall != tall || old.ltr != ltr;
}

/// [text] with the words marked, as with a marker pen, that the model had
/// written otherwise.
class Marked extends StatelessWidget {
  const Marked(this.text, this.draft, {super.key});

  final String text;
  final String draft;

  /// Which words of [now] are not in [before], in order.
  static List<bool> changed(List<String> before, List<String> now) {
    final n = before.length, m = now.length;
    final best = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        best[i][j] = before[i] == now[j] ? best[i + 1][j + 1] + 1 : math.max(best[i + 1][j], best[i][j + 1]);
      }
    }
    final out = List.filled(m, true);
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (before[i] == now[j]) {
        out[j] = false;
        i++;
        j++;
      } else if (best[i + 1][j] >= best[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final words = text.split(RegExp(r'\s+'));
    final mark = changed(draft.split(RegExp(r'\s+')), words);
    final on = TextStyle(background: Paint()..color = c.marker);
    return Text.rich(
      TextSpan(children: [
        for (final (i, w) in words.indexed) ...[TextSpan(text: w, style: mark[i] ? on : null), const TextSpan(text: ' ')],
      ]),
      style: Lined.style.copyWith(color: c.ink),
      strutStyle: Lined.strut,
    );
  }
}

// ---------------------------------------------------------------- the sound
/// A clip as a tape: play, see where somebody speaks, touch that place to
/// hear it again, and hear it slowly.
class Tape extends StatefulWidget {
  const Tape(this.sound, {super.key, required this.seconds, this.flac, this.loading = false});

  final ClipSound sound;
  final double seconds;

  /// The sound itself, once it is here.
  final Uint8List? flac;
  final bool loading;

  @override
  State<Tape> createState() => _TapeState();
}

class _TapeState extends State<Tape> {
  Uint8List? _of;
  List<double>? _wave;

  List<double>? get wave {
    if (!identical(_of, widget.flac)) {
      _of = widget.flac;
      _wave = _of == null ? null : waveOf(_of!);
    }
    return _wave;
  }

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final sound = widget.sound;
    return ListenableBuilder(
      listenable: sound,
      builder: (context, _) => Row(children: [
        SizedBox(
          width: 72,
          child: KeyButton(
            sound.playing ? 'ودروئ' : 'واورئ',
            key: const Key('clip-play'),
            icon: sound.playing ? Icons.pause_rounded : (sound.at >= 1 ? Icons.replay_rounded : Icons.play_arrow_rounded),
            busy: widget.loading,
            onPressed: sound.toggle,
            tall: 56,
            bare: true,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            void to(double x) => sound.seek((x / box.maxWidth).clamp(0.0, 1.0));
            return Semantics(
              slider: true,
              label: 'د غږ ځای',
              value: '${percent((sound.at * 100).round(), 100)}٪',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('clip-place'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: widget.loading ? null : (d) => to(d.localPosition.dx),
                  onHorizontalDragUpdate: widget.loading ? null : (d) => to(d.localPosition.dx),
                  child: CustomPaint(
                    size: Size(box.maxWidth, 60),
                    painter: _WavePainter(wave, sound.at.clamp(0.0, 1.0), c.dark ? Look.marigold : Look.board, c.line, Look.marigoldDeep),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(width: 10),
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${digits(widget.seconds.round())} ث', style: Look.title(13, color: c.dim)),
          const SizedBox(height: 4),
          Semantics(
            button: true,
            selected: sound.slow,
            label: 'ورو یې واورئ',
            excludeSemantics: true,
            child: InkWell(
              key: const Key('clip-slow'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => sound.setSlow(!sound.slow),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: sound.slow ? Look.marigold : Colors.transparent,
                  border: Border.all(color: sound.slow ? Look.marigoldDeep : c.line, width: 1.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('ورو', style: Look.title(14, color: sound.slow ? Look.onMarigold : c.ink)),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Time goes to the right, as in every player.
class _WavePainter extends CustomPainter {
  const _WavePainter(this.wave, this.at, this.heard, this.still, this.needle);
  final List<double>? wave;
  final double at;
  final Color heard;
  final Color still;
  final Color needle;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final w = wave;
    final p = Paint()..strokeCap = StrokeCap.round;
    if (w == null) {
      p.strokeWidth = 6;
      canvas
        ..drawLine(Offset(3, mid), Offset(size.width - 3, mid), p..color = still)
        ..drawLine(Offset(3, mid), Offset(math.max(3, at * (size.width - 3)), mid), p..color = heard);
    } else {
      final step = size.width / w.length;
      p.strokeWidth = step * 0.58;
      for (var i = 0; i < w.length; i++) {
        final x = (i + 0.5) * step, h = math.max(1.5, w[i] * (mid - 4));
        canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), p..color = (i + 0.5) / w.length <= at ? heard : still);
      }
    }
    final x = (at * size.width).clamp(1.5, size.width - 1.5);
    canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        p
          ..color = needle
          ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.at != at || !identical(old.wave, wave) || old.heard != heard;
}

// ---------------------------------------------------------------- telling and asking
void toast(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Runs [work]; what went wrong is told at the bottom of the screen.
Future<bool> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } on ClassError catch (e) {
    if (context.mounted) toast(context, e.message);
    return false;
  }
}

/// A yes or no before something that cannot be undone.
Future<bool> sure(BuildContext context, String title, String text, String yes, {bool danger = true}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(children: [
            Expanded(child: KeyButton('نه', kind: KeyKind.plain, onPressed: () => Navigator.pop(context, false))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: KeyButton(yes, kind: danger ? KeyKind.no : KeyKind.main, onPressed: () => Navigator.pop(context, true))),
          ]),
        ],
      ),
    ) ??
    false;

/// What went wrong, or must be known, where the person looks.
class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.again, this.good = false});

  final String? message;
  final VoidCallback? again;

  /// Something to know, nothing wrong.
  final bool good;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final k = good ? c.wait : c.no;
    if (message == null) return const SizedBox(width: double.infinity);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
      decoration: BoxDecoration(color: c.paper, border: BorderDirectional(start: BorderSide(color: k, width: 5))),
      child: Row(children: [
        Expanded(child: Text(message!, style: Look.text(16, color: c.ink))),
        if (again != null) TextButton(onPressed: again, child: const Text('بیا هڅه')),
      ]),
    );
  }
}

/// Nothing here, and what to do about it.
class Nothing extends StatelessWidget {
  const Nothing(this.icon, this.title, {super.key, this.text, this.action});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Icon(icon, size: 56, color: c.dark ? Look.marigold : Look.board),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: Look.title(19, color: c.ink)),
            if (text != null) ...[const SizedBox(height: 6), Text(text!, textAlign: TextAlign.center, style: Look.text(17, color: c.dim))],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- pages
/// A page that was opened from another.
class Sheet extends StatelessWidget {
  const Sheet(this.title, {super.key, required this.body, this.actions = const [], this.foot, this.wide = 760});

  final String title;
  final Widget body;
  final List<Widget> actions;

  /// The buttons that stay at the bottom.
  final Widget? foot;
  final double wide;

  Widget _middle(Widget w) => Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: wide), child: w));

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions, toolbarHeight: 60),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(child: _middle(body)),
          if (foot != null)
            Container(
              decoration: BoxDecoration(color: c.paper, border: Border(top: BorderSide(color: c.line, width: 1.5))),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: _middle(foot!),
            ),
        ]),
      ),
    );
  }
}

/// Shows what [load] brings, a turning mark meanwhile, and its trouble.
/// Pulling down asks again.
class Loaded<T> extends StatelessWidget {
  const Loaded({super.key, required this.value, required this.trouble, required this.load, required this.builder, this.above});

  final T? value;
  final String? trouble;
  final Future<void> Function() load;
  final List<Widget> Function(BuildContext context, T value) builder;

  /// Reaches from edge to edge.
  final Widget? above;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final edge = math.max(14.0, (MediaQuery.sizeOf(context).width - 780) / 2);
    return LayoutBuilder(builder: (context, box) {
      final side = math.min(edge, math.max(14.0, (box.maxWidth - 780) / 2));
      return RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom), children: [
          ?above,
          Padding(
            padding: EdgeInsets.fromLTRB(side, 14, side, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (trouble != null) ...[Notice(trouble, again: load), const SizedBox(height: 12)],
              if (v != null)
                ...builder(context, v)
              else if (trouble == null)
                const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator())),
            ]),
          ),
        ]),
      );
    });
  }
}

/// Loads something of the owner's when it is shown, and again on demand.
mixin Asks<W extends StatefulWidget, T> on State<W> {
  T? value;
  String? trouble;

  Future<T> ask();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final v = await ask();
      if (!mounted) return;
      setState(() {
        value = v;
        trouble = null;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }
}

Future<T?> openPage<T>(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => page));

// ---------------------------------------------------------------- what somebody has done
/// The three states of what somebody sent, as one table.
class Tally extends StatelessWidget {
  const Tally({super.key, required this.waiting, required this.yes, required this.no, this.onTap});

  final Told waiting;
  final Told yes;
  final Told no;
  final void Function(String state, String title)? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    Widget one(Told t, String state, String label, IconData icon, Color k) {
      final row = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Icon(icon, size: 22, color: k),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
              Text(label, style: Look.title(15.5, color: c.ink)),
              Text(t.clips == 0 ? '—' : '${digits(t.clips)} ټوټې · ${howLong(t.hours)}', style: Look.text(16, color: t.clips == 0 ? c.dim : c.ink)),
            ]),
          ),
          SizedBox(width: 26, child: onTap == null || t.clips == 0 ? null : Icon(Icons.chevron_right_rounded, size: 22, color: c.dim)),
        ]),
      );
      return onTap == null || t.clips == 0 ? row : InkWell(onTap: () => onTap!(state, label), child: row);
    }

    return Leaf(
      padding: EdgeInsets.zero,
      child: Column(children: [
        one(yes, 'yes', 'منل شوې', Icons.check_circle_rounded, c.yes),
        Divider(height: 1.5, thickness: 1.5, color: c.line),
        one(waiting, 'waiting', 'د مدیر پرېکړې ته', Icons.schedule_rounded, c.wait),
        Divider(height: 1.5, thickness: 1.5, color: c.line),
        one(no, 'no', 'رد شوې', Icons.cancel_rounded, c.no),
      ]),
    );
  }
}

/// In what condition these clips are: languages, where from, how clean,
/// and whether the text was looked at.
class Conditions extends StatelessWidget {
  const Conditions(this.told, {super.key});

  final Told told;

  @override
  Widget build(BuildContext context) {
    if (told.clips == 0) return const SizedBox.shrink();
    final c = Look.of(context);
    final noisy = percent(told.noisy, told.clips), same = percent(told.same, told.clips);
    const from = {'mic': ('په مایکروفون ثبت', Icons.mic_rounded), 'file': ('فایل', Icons.folder_rounded), 'radio': ('راډیو', Icons.radio_rounded)};
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final e in told.langs.entries) Stamp('${languages[e.key] ?? e.key} ${howLong(e.value)}'),
      for (final e in told.kinds.entries)
        if (from[e.key] case (final name, final icon)) Stamp(name, icon: icon),
      noisy == 0 ? Stamp('پاک غږ', icon: Icons.volume_up_rounded, color: c.yes) : Stamp('${digits(noisy)}٪ شور لري', icon: Icons.grain_rounded, color: noisy > 30 ? c.no : c.wait),
      // Whoever sends nearly everything as the model wrote it may not have listened.
      if (same > 80 && told.clips > 5) Stamp('${digits(same)}٪ متن یې نه دی بدل کړی', icon: Icons.content_copy_rounded, color: c.wait),
    ]);
  }
}

/// The languages, one of them chosen.
class LanguageChoice extends StatelessWidget {
  const LanguageChoice(this.lang, {super.key, required this.onChanged});

  final String lang;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final e in languages.entries)
        Semantics(
          button: true,
          selected: e.key == lang,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onChanged(e.key),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: e.key == lang ? Look.board : c.paper,
                border: Border.all(color: e.key == lang ? Look.board : c.line, width: 1.5),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(e.value, style: Look.title(14, color: e.key == lang ? Look.chalk : c.ink)),
            ),
          ),
        ),
    ]);
  }
}
