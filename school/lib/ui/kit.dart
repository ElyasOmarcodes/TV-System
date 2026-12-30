import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import 'look.dart';
import 'motion.dart';
import 'words.dart';

// ---------------------------------------------------------------- keys
enum Kind { main, soft, yes, no, plain }

/// The large keys: soft, coloured, and they give way under the finger.
class Cta extends StatelessWidget {
  const Cta(this.text, {super.key, this.icon, required this.onTap, this.kind = Kind.main, this.busy = false, this.tall = 56, this.tone});

  final String text;
  final IconData? icon;
  final VoidCallback? onTap;
  final Kind kind;
  final bool busy;
  final double tall;

  /// Another colour than the program's own.
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), on = onTap != null && !busy;
    final strong = kind == Kind.main || kind == Kind.yes || kind == Kind.no;
    final (Color a, Color b, Color ink) = switch (kind) {
      Kind.main when tone != null => (tone!.light, tone!.deep, tone!.on),
      Kind.main => (Color.lerp(l.accent.silk[1], l.accent.silk[2], 0.35)!, l.accent.key, Colors.white),
      Kind.yes => (const Color(0xFF35B873), const Color(0xFF14783F), Colors.white),
      Kind.no => (const Color(0xFFF2616C), const Color(0xFFC92A3A), Colors.white),
      Kind.soft => (tone?.veil(l) ?? l.key.withValues(alpha: 0.12), tone?.veil(l) ?? l.key.withValues(alpha: 0.12), tone?.word(l) ?? l.key),
      Kind.plain => (l.sunk, l.sunk, l.ink),
    };
    return Press(
      onTap: on ? onTap : null,
      child: AnimatedOpacity(
        opacity: onTap == null ? 0.45 : 1,
        duration: const Duration(milliseconds: 200),
        child: Container(
          constraints: BoxConstraints(minHeight: tall),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: ShapeDecoration(
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [a, b]),
            shape: Look.round(tall * 0.38),
            shadows: strong && onTap != null ? l.shade(b, 0.9) : null,
          ),
          child: Center(
            widthFactor: 1,
            child: busy
                ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 3, color: ink))
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, size: 22, color: ink), const SizedBox(width: 9)],
                      Text(text, style: l.title.copyWith(color: ink, height: 1.35)),
                    ]),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A small round key with only a mark.
class Dot extends StatelessWidget {
  const Dot(this.icon, {super.key, required this.tip, required this.onTap, this.size = 46, this.color, this.ground, this.badge = 0, this.turning = false});

  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final double size;
  final Color? color;
  final Color? ground;
  final int badge;
  final bool turning;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Tooltip(
      message: tip,
      excludeFromSemantics: true,
      child: Press(
        label: tip,
        onTap: onTap,
        deep: 0.1,
        child: SizedBox.square(
          dimension: size,
          child: Stack(clipBehavior: Clip.none, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              decoration: ShapeDecoration(color: ground ?? l.card, shape: Look.round(size * 0.38), shadows: ground == null ? l.shade(null, 0.6) : null),
              alignment: Alignment.center,
              child: turning
                  ? SizedBox.square(dimension: size * 0.4, child: CircularProgressIndicator(strokeWidth: 2.6, color: color ?? l.ink))
                  : Icon(icon, size: size * 0.48, color: onTap == null ? l.faint : color ?? l.ink),
            ),
            if (badge > 0) PositionedDirectional(top: -4, end: -4, child: Badge2(badge)),
          ]),
        ),
      ),
    );
  }
}

/// How many wait, on the corner of something.
class Badge2 extends StatelessWidget {
  const Badge2(this.n, {super.key});
  final int n;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 21),
        height: 21,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: const Color(0xFFE02D5F), shape: StadiumBorder(side: BorderSide(color: Look.of(context).card, width: 2))),
        child: Text(n > 99 ? '۹۹+' : digits(n), textScaler: TextScaler.noScaling, style: Look.of(context).small.copyWith(color: Colors.white, fontSize: 11, height: 1.2, fontWeight: FontWeight.w700)),
      );
}

// ---------------------------------------------------------------- cards
/// A soft card.
class Leaf extends StatelessWidget {
  const Leaf({super.key, required this.child, this.pad = const EdgeInsets.all(18), this.onTap, this.onLongPress, this.round = 28, this.ground, this.edge, this.flat = false});

  final Widget child;
  final EdgeInsetsGeometry pad;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double round;
  final Color? ground;
  final Color? edge;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      width: double.infinity,
      padding: pad,
      clipBehavior: pad == EdgeInsets.zero ? Clip.antiAlias : Clip.none,
      decoration: ShapeDecoration(
        color: ground ?? l.card,
        shape: Look.round(round, side: edge == null ? (l.dark ? BorderSide(color: Colors.white.withValues(alpha: 0.05)) : BorderSide.none) : BorderSide(color: edge!, width: 2)),
        shadows: flat ? null : l.shade(),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    return onTap == null && onLongPress == null ? box : Press(onTap: onTap, onLongPress: onLongPress, deep: 0.018, child: box);
  }
}

/// The mark of a section on its own colour.
class Gem extends StatelessWidget {
  const Gem(this.icon, this.tone, {super.key, this.size = 46});
  final IconData icon;
  final Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(gradient: tone.sweep, shape: Look.round(size * 0.36), shadows: Look.of(context).shade(tone.deep, 0.55)),
        child: Icon(icon, size: size * 0.52, color: tone.on),
      );
}

/// One of the things one can do: a card in its full colour, with light rings
/// behind the mark.
class Tile extends StatelessWidget {
  const Tile(this.icon, this.tone, this.title, this.text, {super.key, required this.onTap, this.badge = 0, this.busy = false, this.tall = 138});

  final IconData icon;
  final Tone tone;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final int badge;
  final bool busy;
  final double tall;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Press(
      onTap: busy ? null : onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: tall),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(gradient: tone.sweep, shape: Look.round(28), shadows: l.shade(tone.deep, 0.8)),
        child: CustomPaint(
          painter: _Rings(tone.on),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: ShapeDecoration(color: tone.on.withValues(alpha: 0.18), shape: Look.round(16)),
                  child: busy
                      ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2.8, color: tone.on))
                      : Icon(icon, size: 25, color: tone.on),
                ),
                const Spacer(),
                if (badge > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: ShapeDecoration(color: tone.on, shape: const StadiumBorder()),
                    child: Text(digits(badge), style: l.label.copyWith(color: tone.on == Colors.white ? tone.deep : Colors.white)),
                  ),
              ]),
              const SizedBox(height: 14),
              Text(title, style: l.title.copyWith(color: tone.on, fontSize: 17.5)),
              Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: l.small.copyWith(color: tone.on.withValues(alpha: 0.92), height: 1.45)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Rings extends CustomPainter {
  const _Rings(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * 0.06, size.height * 0.98);
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(c, size.shortestSide * 0.27 * i, Paint()..color = color.withValues(alpha: 0.075));
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.color != color;
}

/// Cards beside each other, as many as there is room for.
class Grid extends StatelessWidget {
  const Grid({super.key, required this.children, this.least = 158, this.gap = 14});
  final List<Widget> children;
  final double least;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        var n = ((box.maxWidth + gap) / (least * math.max(1.0, scale) + gap)).floor().clamp(1, math.max<int>(1, children.length)).toInt();
        // Full rows, where that costs little: eight are four and four.
        for (var k = n; k >= n * 0.6 && children.length > n; k--) {
          if (children.length % k == 0) {
            n = k;
            break;
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i += n) ...[
            if (i > 0) SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = i; k < math.min(i + n, children.length); k++) ...[
                  if (k > i) SizedBox(width: gap),
                  Expanded(child: children[k]),
                ],
              ]),
            ),
          ],
        ]);
      });
}

/// The heading of a part of a page.
class Part extends StatelessWidget {
  const Part(this.text, {super.key, this.end, this.top = 26});
  final String text;
  final Widget? end;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(6, top, 4, 10),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: Look.of(context).title.copyWith(fontSize: 18)))),
          ?end,
        ]),
      );
}

/// A word on a soft ground.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.icon, this.tone, this.color, this.strong = false});
  final String text;
  final IconData? icon;
  final Tone? tone;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final ink = color ?? tone?.word(l) ?? l.dim;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: ShapeDecoration(color: strong ? ink : (tone?.veil(l) ?? (color == null ? l.sunk : ink.withValues(alpha: 0.12))), shape: const StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 15, color: strong ? l.card : ink), const SizedBox(width: 5)],
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small.copyWith(color: strong ? l.card : ink, fontWeight: FontWeight.w500))),
      ]),
    );
  }
}

/// The first letter of somebody, always on the same colour.
class Face extends StatelessWidget {
  const Face(this.name, {super.key, this.size = 48, this.on = true, this.fresh = false});
  final String name;
  final double size;
  final bool on;

  /// They were here today.
  final bool fresh;

  static const _tones = [Tone.violet, Tone.sea, Tone.coral, Tone.sky, Tone.rose, Tone.leaf, Tone.orchid];

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final tone = on ? _tones[name.runes.fold(0, (a, b) => (a * 31 + b) % 9973) % _tones.length] : Tone.slate;
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          alignment: Alignment.center,
          decoration: ShapeDecoration(gradient: tone.sweep, shape: Look.round(size * 0.38)),
          child: Text(name.isEmpty ? '؟' : String.fromCharCode(name.runes.first).toUpperCase(),
              textScaler: TextScaler.noScaling, style: l.title.copyWith(color: tone.on, fontSize: size * 0.42, fontWeight: FontWeight.w700, height: 1.2)),
        ),
        if (fresh)
          PositionedDirectional(
            bottom: -2,
            end: -2,
            child: Container(width: 14, height: 14, decoration: BoxDecoration(color: const Color(0xFF2BB673), shape: BoxShape.circle, border: Border.all(color: l.card, width: 2.5))),
          ),
      ]),
    );
  }
}

/// How full something is.
class Meter extends StatelessWidget {
  const Meter(this.part, {super.key, this.tall = 10, this.tone, this.colors, this.track});

  /// Null: something goes on, nobody knows how long.
  final double? part;
  final double tall;
  final Tone? tone;
  final List<Color>? colors;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final c = colors ?? (tone == null ? [l.accent.silk[2], l.accent.silk[1]] : [tone!.light, tone!.deep]);
    return ClipRRect(
      borderRadius: BorderRadius.circular(tall),
      child: Container(
        height: tall,
        color: track ?? l.sunk,
        child: part == null
            ? LinearProgressIndicator(minHeight: tall, color: c.last, backgroundColor: Colors.transparent)
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: part!.clamp(0.0, 1.0)),
                duration: Duration(milliseconds: l.motion ? 900 : 0),
                curve: Curves.easeOutQuart,
                builder: (context, v, _) => FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: v == 0 ? 0 : math.max(v, 0.02),
                  child: DecoratedBox(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(tall), gradient: LinearGradient(begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd, colors: c)),
                  ),
                ),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------- choosing
/// One of a few: the light slides to what is chosen.
class Pick<T> extends StatelessWidget {
  const Pick({super.key, required this.value, required this.of, required this.onPick, this.tall = 46, this.tone});

  final T value;
  final Map<T, (String, IconData?)> of;
  final ValueChanged<T> onPick;
  final double tall;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final keys = of.keys.toList(), at = keys.indexOf(value);
    return Container(
      height: tall * math.max(1, MediaQuery.textScalerOf(context).scale(10) / 11),
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: l.sunk, shape: Look.round(tall * 0.4)),
      child: Stack(children: [
        if (at >= 0)
          AnimatedAlign(
            duration: Duration(milliseconds: l.motion ? 380 : 0),
            curve: Curves.easeOutBack,
            alignment: AlignmentDirectional(keys.length == 1 ? 0 : -1 + 2 * at / (keys.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / keys.length,
              heightFactor: 1,
              child: DecoratedBox(decoration: ShapeDecoration(color: l.dark ? l.line : l.card, shape: Look.round(tall * 0.34), shadows: l.shade(null, 0.7))),
            ),
          ),
        Row(children: [
          for (final k in keys)
            Expanded(
              child: Semantics(
                button: true,
                selected: k == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(k),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (of[k]!.$2 case final icon?) ...[Icon(icon, size: 18, color: k == value ? (tone?.word(l) ?? l.key) : l.dim), const SizedBox(width: 6)],
                          Text(of[k]!.$1, style: l.label.copyWith(color: k == value ? (tone?.word(l) ?? l.key) : l.dim, height: 1.3)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

Map<String, (String, IconData?)> tongues({bool short = true}) =>
    {for (final e in languages.entries) e.key: (short && e.key == 'fa' ? 'دري' : e.value, null)};

/// A word that can be switched on and off.
class Chip2 extends StatelessWidget {
  const Chip2(this.text, {super.key, required this.on, required this.onTap, this.icon, this.tone});
  final String text;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), c = tone?.deep ?? l.key, ink = on ? (tone?.on ?? l.onKey) : l.ink;
    return Semantics(
      selected: on,
      child: Press(
        onTap: onTap,
        deep: 0.05,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: ShapeDecoration(color: on ? c : l.card, shape: StadiumBorder(side: BorderSide(color: on ? c : l.line, width: 1.2))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 17, color: ink), const SizedBox(width: 6)],
            Flexible(child: Text(text, style: l.label.copyWith(color: ink, height: 1.3, fontWeight: FontWeight.w500))),
          ]),
        ),
      ),
    );
  }
}

/// A line of a list: mark, words, and what is at the end.
class Row2 extends StatelessWidget {
  const Row2({super.key, required this.icon, required this.title, this.text, this.tone, this.end, this.onTap, this.color});
  final IconData icon;
  final String title;
  final String? text;
  final Tone? tone;
  final Widget? end;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), t = tone ?? Tone.slate;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: ShapeDecoration(color: color?.withValues(alpha: 0.12) ?? t.veil(l), shape: Look.round(15)),
            child: Icon(icon, size: 22, color: color ?? t.word(l)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: l.title.copyWith(fontSize: 15.5, color: color)),
              if (text != null) Text(text!, style: l.small),
            ]),
          ),
          if (end != null) ...[const SizedBox(width: 10), end!] else if (onTap != null) Icon(Icons.chevron_right_rounded, color: l.faint),
        ]),
      ),
    );
  }
}

/// Lines under each other on one card.
class Rows extends StatelessWidget {
  const Rows(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Leaf(
        pad: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(indent: 72, endIndent: 16), w],
        ]),
      );
}

// ---------------------------------------------------------------- telling and asking
/// [up]: so high above the bottom, where there are keys one needs meanwhile.
void toast(BuildContext context, String text, {IconData? icon, String? action, VoidCallback? onAction, Duration stay = const Duration(seconds: 4), double up = 0}) {
  final l = Look.of(context);
  final ground = l.dark ? const Color(0xFFEDE8FB) : const Color(0xFF2B2145), ink = l.dark ? const Color(0xFF211A36) : Colors.white;
  final wide = MediaQuery.sizeOf(context).width;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ground,
      elevation: 8,
      margin: EdgeInsets.symmetric(horizontal: math.max(16, (wide - 520) / 2), vertical: 12) + EdgeInsets.only(bottom: up),
      padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 8, 6),
      shape: Look.round(24),
      duration: stay,
      content: Row(children: [
        if (icon != null) ...[Icon(icon, color: ink, size: 22), const SizedBox(width: 10)],
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(text, style: l.body.copyWith(color: ink, height: 1.5)))),
        if (action != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: l.dark ? l.accent.key : l.accent.night),
            onPressed: () {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              onAction?.call();
            },
            child: Text(action),
          ),
      ]),
    ));
}

/// Runs [work]; what went wrong is told at the bottom of the screen.
Future<bool> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } on ClassError catch (e) {
    if (context.mounted) toast(context, e.message, icon: Icons.error_outline_rounded);
    return false;
  }
}

/// A yes or no before something that cannot be undone.
Future<bool> sure(BuildContext context, String title, String text, String yes, {bool danger = true, IconData? icon}) async =>
    await ask<bool>(
      context,
      icon: icon ?? (danger ? Icons.warning_amber_rounded : Icons.help_outline_rounded),
      tone: danger ? Tone.rose : Tone.violet,
      title: title,
      body: (context) => Text(text, textAlign: TextAlign.center, style: Look.of(context).body.copyWith(color: Look.of(context).dim)),
      keys: (context) => [
        Expanded(child: Cta('نه', kind: Kind.plain, onTap: () => Navigator.pop(context, false))),
        Expanded(flex: 2, child: Cta(yes, kind: danger ? Kind.no : Kind.main, onTap: () => Navigator.pop(context, true))),
      ],
    ) ??
    false;

/// A question in the middle of the screen.
Future<T?> ask<T>(BuildContext context,
        {required IconData icon, required Tone tone, required String title, required WidgetBuilder body, required List<Widget> Function(BuildContext) keys}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'بندول',
      barrierColor: const Color(0xFF1A0F33).withValues(alpha: 0.45),
      transitionDuration: Duration(milliseconds: Look.of(context).motion ? 320 : 1),
      transitionBuilder: (context, t, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: t, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: 0.88, end: 1.0).animate(CurvedAnimation(parent: t, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)), child: child),
      ),
      pageBuilder: (context, _, _) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(22, 22, 22, 22 + MediaQuery.viewInsetsOf(context).bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Leaf(
                round: 34,
                pad: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Gem(icon, tone, size: 58)),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: Look.of(context).head),
                  const SizedBox(height: 8),
                  body(context),
                  const SizedBox(height: 22),
                  Row(children: [
                    for (final (i, k) in keys(context).indexed) ...[if (i > 0) const SizedBox(width: 10), k],
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );

/// Asks for a few words.
Future<String?> write(BuildContext context,
    {required IconData icon,
    required Tone tone,
    required String title,
    required String yes,
    String text = '',
    String hint = '',
    String start = '',
    int lines = 1,
    TextDirection? way,
    String? Function(String)? wrong}) {
  final c = TextEditingController(text: start);
  final bad = ValueNotifier<String?>(null);
  return ask<String>(
    context,
    icon: icon,
    tone: tone,
    title: title,
    body: (context) => ValueListenableBuilder(
      valueListenable: bad,
      builder: (context, why, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (text.isNotEmpty) ...[Text(text, textAlign: TextAlign.center, style: Look.of(context).body.copyWith(color: Look.of(context).dim)), const SizedBox(height: 14)],
        TextField(
          key: const Key('words'),
          controller: c,
          autofocus: true,
          minLines: lines,
          maxLines: math.max(lines, lines == 1 ? 1 : 10),
          textDirection: way,
          style: Look.of(context).body,
          decoration: InputDecoration(hintText: hint, hintTextDirection: way, errorText: why, errorMaxLines: 3),
          onSubmitted: lines == 1 ? (v) => Navigator.pop(context, v) : null,
          onChanged: (_) => bad.value = null,
        ),
      ]),
    ),
    keys: (context) => [
      Expanded(child: Cta('نه', kind: Kind.plain, onTap: () => Navigator.pop(context))),
      Expanded(
        flex: 2,
        child: Cta(yes, key: const Key('words-ok'), onTap: () {
          bad.value = wrong?.call(c.text);
          if (bad.value == null) Navigator.pop(context, c.text);
        }),
      ),
    ],
  );
}

/// Choices that come up from the bottom.
Future<T?> choose<T>(BuildContext context, {required String title, String? text, required List<Widget> Function(BuildContext) of}) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 10, 18, 20 + MediaQuery.viewPaddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 44, height: 5, decoration: ShapeDecoration(color: Look.of(context).line, shape: const StadiumBorder()))),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: Look.of(context).head),
          if (text != null) Text(text, textAlign: TextAlign.center, style: Look.of(context).body.copyWith(color: Look.of(context).dim)),
          const SizedBox(height: 18),
          for (final (i, w) in of(context).indexed) ...[if (i > 0) const SizedBox(height: 10), Rise(i, child: w)],
        ]),
      ),
    );

/// What went wrong, or must be known, where the person looks.
class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.again, this.tone, this.icon, this.onClose});

  final String? message;
  final VoidCallback? again;

  /// Something to know; without it something is wrong.
  final Tone? tone;
  final IconData? icon;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), k = tone?.word(l) ?? l.no;
    return Grow(
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
              decoration: ShapeDecoration(color: tone?.veil(l) ?? Color.alphaBlend(l.no.withValues(alpha: l.dark ? 0.16 : 0.08), l.card), shape: Look.round(22)),
              child: Row(children: [
                Icon(icon ?? (tone == null ? Icons.error_outline_rounded : Icons.info_outline_rounded), size: 22, color: k),
                const SizedBox(width: 10),
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(message!, style: l.body.copyWith(fontSize: 14.5, height: 1.55)))),
                if (again != null) TextButton(style: TextButton.styleFrom(foregroundColor: k), onPressed: again, child: const Text('بیا هڅه')),
                if (onClose != null) IconButton(tooltip: 'پټ یې کړئ', onPressed: onClose, icon: Icon(Icons.close_rounded, size: 20, color: k)),
              ]),
            ),
    );
  }
}

/// Nothing here, and what to do about it.
class Nothing extends StatelessWidget {
  const Nothing(this.icon, this.tone, this.title, {super.key, this.text, this.action});
  final IconData icon;
  final Tone tone;
  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 30, 24, 30),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Rise(
            0,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: _Floating(child: CustomPaint(painter: _Halo(tone, l), child: Padding(padding: const EdgeInsets.all(44), child: Gem(icon, tone, size: 84))))),
              Text(title, textAlign: TextAlign.center, style: l.head),
              if (text != null) ...[const SizedBox(height: 6), Text(text!, textAlign: TextAlign.center, style: l.body.copyWith(color: l.dim))],
              if (action != null) ...[const SizedBox(height: 22), action!],
            ]),
          ),
        ),
      ),
    );
  }
}

class _Halo extends CustomPainter {
  const _Halo(this.tone, this.l);
  final Tone tone;
  final Look l;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas
      ..drawCircle(c, r * 0.94, Paint()..color = tone.light.withValues(alpha: l.dark ? 0.07 : 0.10))
      ..drawCircle(c, r * 0.72, Paint()..color = tone.light.withValues(alpha: l.dark ? 0.10 : 0.15));
    for (final (a, far, s, t) in const [(0.6, 0.95, 7.0, Tone.amber), (2.4, 0.9, 5.0, Tone.sea), (3.9, 0.98, 8.0, Tone.rose), (5.3, 0.86, 5.0, Tone.sky)]) {
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * r * far, s, Paint()..color = t.light);
    }
  }

  @override
  bool shouldRepaint(_Halo old) => old.tone != tone || old.l != l;
}

/// Up and down, slowly, as if on water.
class _Floating extends StatefulWidget {
  const _Floating({required this.child});
  final Widget child;

  @override
  State<_Floating> createState() => _FloatingState();
}

class _FloatingState extends State<_Floating> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Look.of(context).motion ? _c.repeat(reverse: true) : _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) => Transform.translate(offset: Offset(0, 5 - 10 * Curves.easeInOut.transform(_c.value)), child: child),
      );
}

/// Grey shapes that shimmer until the real thing has come.
class Waiting extends StatefulWidget {
  const Waiting({super.key, this.rows = 4});
  final int rows;

  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Look.of(context).motion ? _c.repeat() : _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Semantics(
      label: 'راځي…',
      child: Column(children: [
        for (var i = 0; i < widget.rows; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) => Container(
                height: i == 0 ? 120 : 76,
                decoration: ShapeDecoration(
                  shape: Look.round(26),
                  gradient: LinearGradient(
                    begin: Alignment(2.6 - 5.2 * _c.value, 0),
                    end: Alignment(1.2 - 5.2 * _c.value, 0.3),
                    colors: [l.sunk, Color.lerp(l.sunk, l.card, 0.75)!, l.sunk],
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- pages
/// The ground of every page: quiet, with a breath of [tone] from above.
class Ground extends StatelessWidget {
  const Ground({super.key, this.tone, required this.child});
  final Tone? tone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), a = tone?.light ?? l.accent.silk[2], b = tone?.light ?? l.accent.silk[3];
    return ColoredBox(
      color: l.page,
      child: CustomPaint(painter: _Glow(a, b, l.dark ? 0.16 : 0.22), child: child),
    );
  }
}

class _Glow extends CustomPainter {
  const _Glow(this.a, this.b, this.much);
  final Color a;
  final Color b;
  final double much;

  @override
  void paint(Canvas canvas, Size size) {
    void light(Offset c, double r, Color color, double m) => canvas.drawCircle(
        c, r, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: m), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)));
    final r = math.max(300.0, math.min(size.width * 0.75, 620.0));
    light(Offset(size.width * 0.92, -40), r, a, much);
    light(Offset(size.width * 0.05, 10), r * 0.8, b, much * 0.75);
  }

  @override
  bool shouldRepaint(_Glow old) => old.a != a || old.b != b || old.much != much;
}

/// A page whose [head] floats: what is scrolled goes under it, and is lost there
/// in the colour of the page. The [body] begins at [topOf].
class Under extends StatefulWidget {
  const Under({super.key, required this.head, required this.body, this.tone});
  final Widget head;
  final Widget body;
  final Tone? tone;

  @override
  State<Under> createState() => _UnderState();
}

class _UnderState extends State<Under> {
  final _gone = ValueNotifier<double>(0);

  @override
  void didUpdateWidget(Under old) {
    super.didUpdateWidget(old);
    if (old.tone != widget.tone) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _gone.value = 0 : null);
  }

  @override
  void dispose() {
    _gone.dispose();
    super.dispose();
  }

  bool _scrolled(ScrollNotification n) {
    if (n.metrics.axis == Axis.vertical && n.depth == 0) _gone.value = (n.metrics.pixels / 28).clamp(0.0, 1.0);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), m = MediaQuery.of(context);
    final tall = 42 + 26 * (m.textScaler.scale(10) / 10).clamp(1.0, 1.25);
    final page = Color.alphaBlend((widget.tone?.light ?? l.accent.silk[2]).withValues(alpha: l.dark ? 0.05 : 0.07), l.page);
    return Stack(children: [
      Positioned.fill(
        child: NotificationListener<ScrollNotification>(
          onNotification: _scrolled,
          child: MediaQuery(data: m.copyWith(padding: m.padding.copyWith(top: m.padding.top + tall)), child: widget.body),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: m.padding.top + tall + 18,
        child: IgnorePointer(
          child: ValueListenableBuilder<double>(
            valueListenable: _gone,
            builder: (context, v, _) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [page.withValues(alpha: v), page.withValues(alpha: 0.94 * v), page.withValues(alpha: 0)],
                  stops: const [0, 0.62, 1],
                ),
              ),
            ),
          ),
        ),
      ),
      Positioned(left: 0, right: 0, top: m.padding.top, height: tall, child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.25, child: widget.head)),
    ]);
  }
}

/// Where a list begins: below the head that floats over it.
double topOf(BuildContext context) => MediaQuery.paddingOf(context).top + 8;

/// Room at the bottom of a list for the bar that floats there.
double under(BuildContext context) => MediaQuery.paddingOf(context).bottom + 24;

/// A page that was opened from another.
class Stage extends StatelessWidget {
  const Stage(this.title, {super.key, required this.body, this.tone, this.icon, this.actions = const [], this.foot, this.wide = 760, this.under});

  final String title;
  final String? under;
  final Tone? tone;
  final IconData? icon;
  final Widget body;
  final List<Widget> actions;

  /// The keys that stay at the bottom.
  final Widget? foot;
  final double wide;

  Widget _middle(Widget w) => Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: wide), child: w));

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), low = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Ground(
        tone: tone,
        child: Column(children: [
          Expanded(
            child: Under(
              tone: tone,
              head: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(children: [
                  if (Navigator.canPop(context)) Dot(Icons.arrow_back_rounded, tip: 'بېرته', key: const Key('back'), onTap: () => Navigator.maybePop(context)),
                  const SizedBox(width: 12),
                  if (icon != null) ...[Gem(icon!, tone ?? Tone.violet, size: 40), const SizedBox(width: 10)],
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.head.copyWith(height: 1.35)),
                      if (under != null) Text(under!, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small.copyWith(height: 1.35)),
                    ]),
                  ),
                  for (final a in actions) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: a),
                ]),
              ),
              body: foot == null ? _middle(body) : Builder(builder: (context) => MediaQuery.removePadding(context: context, removeBottom: true, child: _middle(body))),
            ),
          ),
          if (foot != null)
            Container(
              width: double.infinity,
              decoration: ShapeDecoration(color: l.card, shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))), shadows: l.shade()),
              padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + low),
              child: _middle(foot!),
            ),
        ]),
      ),
    );
  }
}

/// What a page shows, one under another, from below its head.
class Pages extends StatelessWidget {
  const Pages(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(padding: EdgeInsets.fromLTRB(16, topOf(context), 16, under(context)), children: children);
}

/// As high as the head that floats above.
class TopRoom extends StatelessWidget {
  const TopRoom({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(height: MediaQuery.paddingOf(context).top);
}

/// The only thing on a page, however small the page is.
class Alone extends StatelessWidget {
  const Alone(this.child, {super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, topOf(context), 16, under(context)), child: Center(child: child));
}

/// Shows what [load] brings, a shimmer meanwhile, and its trouble. Pulling
/// down asks again.
class Loaded<T> extends StatelessWidget {
  const Loaded({super.key, required this.value, required this.trouble, required this.load, required this.builder, this.above = const [], this.wide = 780});

  final T? value;
  final String? trouble;
  final Future<void> Function() load;
  final List<Widget> Function(BuildContext context, T value) builder;

  /// What stands there before anything has come.
  final List<Widget> above;
  final double wide;

  @override
  Widget build(BuildContext context) {
    final v = value;
    return LayoutBuilder(builder: (context, box) {
      final side = math.max(16.0, (box.maxWidth - wide) / 2);
      return RefreshIndicator(
        onRefresh: load,
        edgeOffset: topOf(context),
        child: ListView(padding: EdgeInsets.fromLTRB(side, topOf(context), side, under(context)), children: [
          ...above,
          if (trouble != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Notice(trouble, again: load)),
          if (v != null)
            for (final (i, w) in builder(context, v).indexed) Rise(i, child: w)
          else if (trouble == null)
            const Waiting(),
        ]),
      );
    });
  }
}

/// Loads something of the server when it is shown, and again on demand.
mixin Asks<W extends StatefulWidget, T> on State<W> {
  T? value;
  String? trouble;

  Future<T> fetch();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final v = await fetch();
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

/// An older server does not know [what] yet; says so, and what to do.
class Unknown extends StatelessWidget {
  const Unknown({super.key});

  @override
  Widget build(BuildContext context) => const Nothing(Icons.system_update_alt_rounded, Tone.sky, 'دا برخه نوی سرور غواړي',
      text: 'مدیر دې په کېګل کې د سرور نوټبوک یو ځل بیا وچلوي. بیا به دا برخه پخپله خلاصه شي.');
}
