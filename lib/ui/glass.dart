import 'dart:ui' as ui show Image, PictureRecorder;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import 'theme.dart';

/// The colours behind the glass: soft lights of lapis, turquoise and
/// saffron. Painted once, small, and stretched: one picture per frame.
class Ambient extends StatelessWidget {
  const Ambient({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? AppColors.darkBackground : AppColors.background;
    return ValueListenableBuilder<bool>(
      valueListenable: AppScope.of(context).settings.effects,
      builder: (context, on, child) => ColoredBox(
        color: bg,
        child: on ? CustomPaint(painter: _Lights(dark, bg), child: RepaintBoundary(child: child)) : child,
      ),
      child: child,
    );
  }
}

class _Lights extends CustomPainter {
  const _Lights(this.dark, this.bg);
  final bool dark;
  final Color bg;

  static final _made = <(bool, int, int), ui.Image>{};

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // One picture for each shape of window, in steps.
    final w = (size.width / 160).ceil() * 10, h = (size.height / 160).ceil() * 10;
    if (_made.length > 6) _made.remove(_made.keys.first)?.dispose();
    final img = _made.putIfAbsent((dark, w, h), () => _draw(w, h));
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium);
  }

  ui.Image _draw(int w, int h) {
    final rec = ui.PictureRecorder();
    final size = Size(w.toDouble(), h.toDouble());
    final c = Canvas(rec)..drawRect(Offset.zero & size, Paint()..color = bg);
    void light(double x, double y, double r, Color color, double a) {
      final at = Offset(x * size.width, y * size.height);
      final radius = r * (size.width + size.height) / 2;
      final box = Rect.fromCircle(center: at, radius: radius);
      c.drawRect(
          box,
          Paint()
            ..shader = RadialGradient(colors: [
              color.withValues(alpha: a),
              color.withValues(alpha: a * 0.5),
              color.withValues(alpha: 0),
            ], stops: const [0, 0.45, 1]).createShader(box));
    }

    if (dark) {
      light(0.95, 0.02, 0.62, const Color(0xFF2C4BE8), 0.55);
      light(0.0, 0.38, 0.5, const Color(0xFF0C8C93), 0.32);
      light(0.9, 0.95, 0.55, const Color(0xFF6A37C8), 0.36);
      light(0.1, 1.0, 0.36, const Color(0xFFC07A1C), 0.16);
    } else {
      light(0.95, 0.0, 0.62, const Color(0xFF6F8DFF), 0.55);
      light(0.0, 0.35, 0.5, const Color(0xFF6FD9D6), 0.45);
      light(0.95, 0.9, 0.55, const Color(0xFFB79BFF), 0.45);
      light(0.08, 1.0, 0.42, const Color(0xFFFFCF87), 0.5);
    }
    final p = rec.endRecording();
    final img = p.toImageSync(w, h);
    p.dispose();
    return img;
  }

  @override
  bool shouldRepaint(_Lights old) => old.dark != dark || old.bg != bg;
}

/// A page of its own: the lights behind everything on it.
class GlassScaffold extends StatelessWidget {
  const GlassScaffold({super.key, this.appBar, required this.body, this.bottomNavigationBar, this.floatingActionButton, this.floatingActionButtonLocation, this.resize = true});

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final bool resize;

  @override
  Widget build(BuildContext context) => Ambient(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          body: body,
          bottomNavigationBar: bottomNavigationBar,
          floatingActionButton: floatingActionButton,
          floatingActionButtonLocation: floatingActionButtonLocation,
          resizeToAvoidBottomInset: resize,
        ),
      );
}

/// The page behind a dialog goes out of focus.
class _Unfocused extends StatelessWidget {
  const _Unfocused({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => !AppScope.of(context).settings.effects.value
      ? child
      : Stack(fit: StackFit.expand, children: [
          IgnorePointer(
            child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: const SizedBox.expand()),
          ),
          child,
        ]);
}

const _veil = Color(0x40070B1C);

Future<T?> showGlassDialog<T>({required BuildContext context, required WidgetBuilder builder}) => showDialog<T>(
      context: context,
      barrierColor: _veil,
      builder: (context) => _Unfocused(child: Builder(builder: builder)),
    );

/// A sheet of glass from below.
Future<T?> showGlassSheet<T>({required BuildContext context, required WidgetBuilder builder, bool isScrollControlled = false}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: true,
      barrierColor: _veil,
      clipBehavior: Clip.antiAlias,
      showDragHandle: false,
      builder: (context) {
        final body = Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(9)),
          ),
          const SizedBox(height: 4),
          Flexible(child: builder(context)),
        ]);
        if (!AppScope.of(context).settings.effects.value) return body;
        return BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: body);
      },
    );

/// The same light for a drop, wherever it is: chosen places, chosen chips.
class DropDecoration extends Decoration {
  const DropDecoration(this.color, {required this.dark, this.radius = 99, this.on = 1});
  final Color color;
  final bool dark;
  final double radius;

  /// 0–1: how much of it is there.
  final double on;

  @override
  Decoration? lerpFrom(Decoration? a, double t) =>
      a is DropDecoration ? DropDecoration(Color.lerp(a.color, color, t)!, dark: dark, radius: radius, on: lerpDouble(a.on, on, t)!) : this;

  @override
  Decoration? lerpTo(Decoration? b, double t) => b is DropDecoration ? b.lerpFrom(this, t) : this;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _DropBox(this);
}

class _DropBox extends BoxPainter {
  _DropBox(this.d);
  final DropDecoration d;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    if (size.isEmpty || d.on <= 0) return;
    canvas
      ..save()
      ..translate(offset.dx + size.width / 2, offset.dy + size.height / 2);
    paintDrop(canvas, Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height), d.color,
        dark: d.dark, radius: d.radius, on: d.on);
    canvas.restore();
  }
}

/// [rect] is around the origin.
void paintDrop(Canvas canvas, Rect rect, Color color, {required bool dark, double radius = 99, double on = 1}) {
  final r = RRect.fromRectAndRadius(rect, Radius.circular(radius > rect.shortestSide / 2 ? rect.shortestSide / 2 : radius));
  canvas
    ..drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
          color.withValues(alpha: (dark ? 0.30 : 0.12) * on),
          color.withValues(alpha: (dark ? 0.16 : 0.20) * on),
        ]).createShader(rect),
    )
    ..drawRRect(
      r.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
          Colors.white.withValues(alpha: (dark ? 0.42 : 0.95) * on),
          Colors.white.withValues(alpha: (dark ? 0.08 : 0.45) * on),
          Colors.white.withValues(alpha: (dark ? 0.2 : 0.7) * on),
        ]).createShader(rect),
    );
}

/// A few choices side by side in a glass tube; the drop flows to the
/// chosen one, as in the bar below.
class GlassSegments<T> extends StatefulWidget {
  const GlassSegments({super.key, required this.segments, required this.selected, required this.onSelectionChanged});

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>> onSelectionChanged;

  @override
  State<GlassSegments<T>> createState() => _GlassSegmentsState<T>();
}

class _GlassSegmentsState<T> extends State<GlassSegments<T>> with SingleTickerProviderStateMixin {
  int get _at => widget.segments.indexWhere((s) => widget.selected.contains(s.value)).clamp(0, widget.segments.length - 1);
  late final _c = AnimationController.unbounded(vsync: this, value: _at.toDouble());

  @override
  void didUpdateWidget(GlassSegments<T> old) {
    super.didUpdateWidget(old);
    final to = _at.toDouble();
    _c.animateWith(SpringSimulation(_GlassBarState._spring, _c.value, to, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final n = widget.segments.length;
    // Every place gets the room of the widest.
    return DecoratedBox(
      decoration: ShapeDecoration(
          color: p.dark ? const Color(0x24000000) : const Color(0x1F3B4C9A), shape: GlassBorder(radius: 99, dark: p.dark, strength: 0.7)),
      child: CustomPaint(
        painter: _Drop(_c, n, rtl, dark: p.dark, color: scheme.primary, fill: p.dark ? null : Colors.white.withValues(alpha: 0.82)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: IntrinsicWidth(
            child: Row(children: [
              for (final (i, s) in widget.segments.indexed)
                Expanded(
                  child: Pressable(
                    scale: 0.94,
                    selected: i == _at,
                    onTap: () => widget.onSelectionChanged({s.value}),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: IconTheme.merge(
                          data: IconThemeData(size: 18, color: i == _at ? scheme.primary : scheme.onSurfaceVariant),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.3,
                                fontWeight: i == _at ? FontWeight.w800 : FontWeight.w600,
                                color: i == _at ? scheme.primary : scheme.onSurface),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (s.icon != null) ...[s.icon!, const SizedBox(width: 6)],
                              ?s.label,
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A pane of glass: what is behind it shines through blurred, its rim
/// catches light.
///
/// Blur is the dearest thing to draw on a phone, so only what floats over
/// other things is made of this; cards and panels lie on the still lights
/// of [Ambient], where clear glass looks the same. Never more than three on
/// screen, and "light look" in the settings turns them
/// into plain surfaces.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.tint, this.padding});

  final Widget child;
  final double radius;
  final Color? tint;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final dark = Palette.of(context).dark;
    final r = BorderRadius.circular(radius);
    final surface = Theme.of(context).colorScheme.surface;
    return ValueListenableBuilder<bool>(
      valueListenable: AppScope.of(context).settings.effects,
      builder: (context, on, child) {
        final body = CustomPaint(
          foregroundPainter: _Rim(radius, dark),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              color: tint ?? surface.withValues(alpha: on ? (dark ? 0.52 : 0.58) : 0.97),
            ),
            child: Material(type: MaterialType.transparency, child: Padding(padding: padding ?? EdgeInsets.zero, child: child)),
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            boxShadow: [
              BoxShadow(color: const Color(0xFF0A1140).withValues(alpha: dark ? 0.5 : 0.13), blurRadius: 24, offset: const Offset(0, 8)),
            ],
          ),
          child: ClipRRect(
            borderRadius: r,
            child: on ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: body) : body,
          ),
        );
      },
      child: child,
    );
  }
}

class _Rim extends CustomPainter {
  const _Rim(this.radius, this.dark);
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) => GlassBorder(radius: radius, dark: dark, strength: 1.1).paint(canvas, Offset.zero & size);

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.dark != dark;
}

/// Feels like a real button: it gives way under the finger at once, and
/// springs back.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap, this.onDown, this.scale = 0.92, this.label, this.onLongPress, this.selected});

  final Widget child;
  final VoidCallback? onTap;

  /// The finger touched it (before it is known to be a tap).
  final VoidCallback? onDown;
  final VoidCallback? onLongPress;
  final double scale;

  /// For the tooltip and screen readers.
  final String? label;
  final bool? selected;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this, value: 1);
  static const _spring = SpringDescription(mass: 1, stiffness: 620, damping: 26);
  bool _focus = false;

  void _to(double v) => _c.animateWith(SpringSimulation(_spring, _c.value, v, _c.velocity));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _tap() {
    buzz(context);
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    Widget w = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: widget.onTap != null,
        mouseCursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _tap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null
              ? null
              : (_) {
                  widget.onDown?.call();
                  _to(widget.scale);
                },
          onTapUp: (_) => _to(1),
          onTapCancel: () => _to(1),
          onTap: widget.onTap == null ? null : _tap,
          onLongPress: widget.onLongPress,
          child: ScaleTransition(
            scale: _c,
            child: _focus
                ? DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: widget.child,
                  )
                : widget.child,
          ),
        ),
      ),
    );
    final label = widget.label;
    if (label != null) w = Tooltip(message: label, excludeFromSemantics: true, child: w);
    return w;
  }
}

/// A light tick under the finger, when the user likes it.
void buzz(BuildContext context) {
  if (AppScope.of(context).settings.haptics.value) HapticFeedback.selectionClick();
}

class BarItem {
  const BarItem(this.label, this.icon, this.selectedIcon, {this.badge});
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Wraps the icon, to show a number on it.
  final Widget Function(Widget icon)? badge;
}

/// The floating bar of a phone: a pane of glass with a drop of light that
/// flows to the chosen place, stretching on its way. It can be dragged
/// along the bar too.
class GlassBar extends StatefulWidget {
  const GlassBar({super.key, required this.items, required this.selected, required this.onSelect});

  final List<BarItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const height = 66.0;

  @override
  State<GlassBar> createState() => _GlassBarState();
}

class _GlassBarState extends State<GlassBar> with SingleTickerProviderStateMixin {
  /// The place of the drop, in items from the start.
  late final _c = AnimationController.unbounded(vsync: this, value: widget.selected.toDouble());
  static const _spring = SpringDescription(mass: 1, stiffness: 340, damping: 27);
  bool _dragging = false;

  void _go(double to) => _c.animateWith(SpringSimulation(_spring, _c.value, to, _c.velocity));

  @override
  void didUpdateWidget(GlassBar old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected && !_dragging) _go(widget.selected.toDouble());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final scheme = Theme.of(context).colorScheme;
    final dark = Palette.of(context).dark;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Glass(
      radius: GlassBar.height / 2,
      child: SizedBox(
        height: GlassBar.height,
        child: LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 10) / n;
          double at(Offset local) {
            final x = (rtl ? box.maxWidth - local.dx : local.dx) - 5;
            return (x / w - 0.5).clamp(0.0, n - 1.0);
          }

          return GestureDetector(
            onHorizontalDragStart: (d) => setState(() => _dragging = true),
            onHorizontalDragUpdate: (d) {
              final before = _c.value.round();
              _c.value = lerpDouble(_c.value, at(d.localPosition), 0.45)!;
              if (_c.value.round() != before) buzz(context);
            },
            onHorizontalDragEnd: (_) {
              final i = _c.value.round().clamp(0, n - 1);
              setState(() => _dragging = false);
              _go(i.toDouble());
              widget.onSelect(i);
            },
            child: Stack(children: [
              // Only the drop is painted while it moves.
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Drop(_c, n, rtl, dark: dark, color: scheme.primary),
                  ),
                ),
              ),
              Positioned.fill(
                left: 5,
                right: 5,
                child: Row(children: [
                  for (var i = 0; i < n; i++)
                    Expanded(
                      child: Pressable(
                        scale: 0.9,
                        selected: i == widget.selected,
                        onTap: () => widget.onSelect(i),
                        child: _BarIcon(widget.items[i], on: i == widget.selected),
                      ),
                    ),
                ]),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

/// Places one under the other, with the same drop: the side bar of a
/// computer and the topics of the settings.
class DropColumn extends StatefulWidget {
  const DropColumn({super.key, required this.selected, required this.children});

  /// All of one height.
  final List<Widget> children;
  final int selected;

  @override
  State<DropColumn> createState() => _DropColumnState();
}

class _DropColumnState extends State<DropColumn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this, value: widget.selected.toDouble());

  @override
  void didUpdateWidget(DropColumn old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected) {
      _c.animateWith(SpringSimulation(_GlassBarState._spring, _c.value, widget.selected.toDouble(), _c.velocity));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _Drop(_c, widget.children.length, false,
            dark: Palette.of(context).dark, color: Theme.of(context).colorScheme.primary, down: true),
        child: RepaintBoundary(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children)),
      );
}

class _BarIcon extends StatelessWidget {
  const _BarIcon(this.item, {required this.on});
  final BarItem item;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = on ? scheme.primary : scheme.onSurface.withValues(alpha: 0.72);
    final icon = Icon(on ? item.selectedIcon : item.icon, size: 25, color: color);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        item.badge?.call(icon) ?? icon,
        const SizedBox(height: 2),
        Text(
          item.label,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(fontSize: 10.5, height: 1.35, color: color, fontWeight: on ? FontWeight.w800 : FontWeight.w600),
        ),
      ]),
    );
  }
}

class _Drop extends CustomPainter {
  _Drop(this.at, this.n, this.rtl, {required this.dark, required this.color, this.fill, this.down = false}) : super(repaint: at);

  /// Places one under the other.
  final bool down;
  final Color? fill;

  final AnimationController at;
  final int n;
  final bool rtl;
  final bool dark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (down) {
      _paintDown(canvas, size);
      return;
    }
    final w = (size.width - 10) / n;
    final p = at.value.clamp(-0.12, n - 0.88);
    // Fast: longer and flatter, like a drop that flows.
    final v = (at.velocity.abs() / 14).clamp(0.0, 1.0);
    final cx = 5 + (p + 0.5) * w;
    final here = Rect.fromCenter(
      center: Offset(rtl ? size.width - cx : cx, size.height / 2),
      width: w * (0.98 + 0.42 * v),
      height: (size.height - 10) * (1 - 0.16 * v),
    ).intersect(Rect.fromLTRB(4, 4, size.width - 4, size.height - 4));
    canvas.translate(here.center.dx, here.center.dy);
    final rect = here.shift(-here.center);
    if (fill case final f?) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)), Paint()..color = f);
    }
    paintDrop(canvas, rect, color, dark: dark);
  }

  void _paintDown(Canvas canvas, Size size) {
    final h = size.height / n;
    final p = at.value.clamp(-0.08, n - 0.92);
    final v = (at.velocity.abs() / 14).clamp(0.0, 1.0);
    canvas.translate(size.width / 2, (p + 0.5) * h);
    paintDrop(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: size.width * (1 - 0.1 * v), height: (h - 6) * (1 + 0.4 * v)),
        color,
        dark: dark);
  }

  @override
  bool shouldRepaint(_Drop old) => old.n != n || old.dark != dark || old.color != color || old.rtl != rtl;
}
