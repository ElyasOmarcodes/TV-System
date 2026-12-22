import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import 'theme.dart';

/// A pane of glass: what is behind it shines through blurred, its rim
/// catches light.
///
/// Blur is the dearest thing to draw on a phone, so there are never more
/// than two panes on screen, and "light look" in the settings turns them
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

/// Light on the edge of the glass: bright at the top left and, weaker,
/// at the bottom right.
class _Rim extends CustomPainter {
  const _Rim(this.radius, this.dark);
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    // From the middle: far coordinates break gradients on some chips.
    canvas.translate(size.width / 2, size.height / 2);
    final rect = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
    final a = dark ? 0.34 : 0.95;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(radius - 0.6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: a),
            Colors.white.withValues(alpha: a * 0.12),
            Colors.white.withValues(alpha: a * 0.1),
            Colors.white.withValues(alpha: a * 0.6),
          ],
          stops: const [0, 0.35, 0.7, 1],
        ).createShader(rect),
    );
  }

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
  _Drop(this.at, this.n, this.rtl, {required this.dark, required this.color}) : super(repaint: at);

  final AnimationController at;
  final int n;
  final bool rtl;
  final bool dark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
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
    final r = RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
    canvas.drawRRect(
      r,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
          color.withValues(alpha: dark ? 0.26 : 0.10),
          color.withValues(alpha: dark ? 0.14 : 0.17),
        ]).createShader(rect),
    );
    canvas.drawRRect(
      r.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
          Colors.white.withValues(alpha: dark ? 0.4 : 0.95),
          Colors.white.withValues(alpha: 0.02),
          Colors.white.withValues(alpha: dark ? 0.2 : 0.7),
        ]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Drop old) => old.n != n || old.dark != dark || old.color != color || old.rtl != rtl;
}
