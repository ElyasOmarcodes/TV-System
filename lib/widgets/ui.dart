import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

bool isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// White rounded panel — the basic block of the dashboard.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: color ?? scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: color == null
            ? BorderSide(color: scheme.outline)
            : BorderSide.none,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class PanelTitle extends StatelessWidget {
  const PanelTitle(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.titleLarge),
              if (subtitle != null) Text(subtitle!, style: t.bodySmall),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key, this.small = false});

  final bool small;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 7 : 10, vertical: 3),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            'ژوندی',
            style: TextStyle(
              color: Colors.white,
              fontSize: small ? 10.5 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Channel logo on a pastel rounded tile; the first letter of the name
/// is shown when there is no logo or it fails to load.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo(this.channel, {super.key, this.size = 52});

  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final letter = Center(
      child: Text(
        channel.letter,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
          color: AppColors.pastelInk(channel.colorIndex, dark),
          height: 1.1,
        ),
      ),
    );
    final url = channel.logoUrl;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: url == null
            ? AppColors.pastel(channel.colorIndex, dark)
            : Colors.white,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: url == null
            ? null
            : Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: url == null
          ? letter
          : Padding(
              padding: EdgeInsets.all(size * 0.08),
              child: Image.network(
                url,
                fit: BoxFit.contain,
                cacheWidth: (size * 3).round(),
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, _, _) => letter,
              ),
            ),
    );
  }
}

/// Small coloured dot: green online, red offline, grey unknown.
class HealthDot extends StatelessWidget {
  const HealthDot({super.key, required this.health, this.size = 9});

  final StreamHealth health;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (color, tip) = switch (health) {
      StreamHealth.online => (const Color(0xFF1E9E6A), 'ژوندی دی'),
      StreamHealth.offline => (const Color(0xFFD64545), 'اوس نه چلېږي'),
      StreamHealth.checking => (const Color(0xFFE0A526), 'ازمویل کېږي'),
      StreamHealth.unknown => (
          Theme.of(context).colorScheme.outline,
          'نه دی ازمویل شوی'
        ),
    };
    return Tooltip(
      message: tip,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    if (!channel.hasYoutube) return const SizedBox.shrink();
    return Tooltip(
      message: channel.youtubeOnly
          ? 'د YouTube له لارې ژوندی'
          : 'مستقیم سټریم، او YouTube د بدیل په توګه',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFFE62117),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text(
          'YouTube',
          style: TextStyle(
            color: Colors.white,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            fontFamily: 'Manrope',
          ),
        ),
      ),
    );
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.state, required this.channel});

  final AppState state;
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final fav = state.isFavorite(channel);
    return IconButton(
      tooltip: fav ? 'له خوښو لرې کړئ' : 'خوښو ته یې ورزیات کړئ',
      onPressed: () => state.toggleFavorite(channel),
      icon: Icon(
        fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: fav
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Round accent play/pause button reflecting the shared player state.
class PlayButton extends StatelessWidget {
  const PlayButton({
    super.key,
    required this.state,
    required this.channel,
    this.size = 44,
  });

  final AppState state;
  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final current = state.isCurrent(channel);
    final loading = current && state.status == PlaybackStatus.loading;
    final playing = current && state.isPlaying;
    return Material(
      color: accent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => state.toggle(channel),
        child: SizedBox(
          width: size,
          height: size,
          child: loading
              ? Padding(
                  padding: EdgeInsets.all(size * 0.28),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: size * 0.58,
                ),
        ),
      ),
    );
  }
}

String channelSubtitle(Channel c) {
  final parts = [
    c.category.label,
    if (c.frequency != null) c.frequency!,
    c.languages.join('، '),
  ];
  return parts.join(' · ');
}

/// Grid card for a TV channel.
class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.state,
    required this.channel,
    required this.onOpen,
  });

  final AppState state;
  final Channel channel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final dark = isDark(context);
    final current = state.isCurrent(channel);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: current ? scheme.primary : scheme.outline,
          width: current ? 1.8 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.pastel(channel.colorIndex, dark),
                      AppColors.pastel(channel.colorIndex + 1, dark),
                    ],
                  ),
                ),
                child: Stack(
                  children: [
                    Center(child: ChannelLogo(channel, size: 74)),
                    const PositionedDirectional(
                      top: 10,
                      start: 10,
                      child: LiveBadge(small: true),
                    ),
                    PositionedDirectional(
                      top: 10,
                      end: 10,
                      child: Row(
                        children: [
                          SourceBadge(channel: channel),
                          if (channel.hasDirect) ...[
                            const SizedBox(width: 6),
                            HealthDot(health: state.healthOf(channel)),
                          ],
                        ],
                      ),
                    ),
                    if (state.isRecording(channel))
                      const PositionedDirectional(
                        bottom: 8,
                        start: 10,
                        child: RecDot(),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          channel.name,
                          style: t.titleMedium?.copyWith(
                            color: current ? scheme.primary : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${channel.category.label} · ${channel.region.label}',
                          style: t.bodySmall,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                  FavoriteButton(state: state, channel: channel),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pulsing red "recording" marker.
class RecDot extends StatefulWidget {
  const RecDot({super.key});

  @override
  State<RecDot> createState() => _RecDotState();
}

class _RecDotState extends State<RecDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_c),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFD64545),
          borderRadius: BorderRadius.circular(99),
        ),
        child: const Text(
          '● ثبت',
          style: TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// List row for a radio station (also used for mixed lists).
class ChannelRow extends StatelessWidget {
  const ChannelRow({
    super.key,
    required this.state,
    required this.channel,
    required this.onOpen,
  });

  final AppState state;
  final Channel channel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final current = state.isCurrent(channel);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            ChannelLogo(channel, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          channel.name,
                          style: t.titleMedium?.copyWith(
                            color: current
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (channel.isTv) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.live_tv_rounded,
                          size: 15,
                          color: t.bodySmall?.color,
                        ),
                      ],
                      const SizedBox(width: 6),
                      SourceBadge(channel: channel),
                      if (channel.hasDirect) ...[
                        const SizedBox(width: 6),
                        HealthDot(health: state.healthOf(channel), size: 8),
                      ],
                      if (state.isRecording(channel)) ...[
                        const SizedBox(width: 6),
                        const RecDot(),
                      ],
                    ],
                  ),
                  Text(
                    channelSubtitle(channel),
                    style: t.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            FavoriteButton(state: state, channel: channel),
            PlayButton(state: state, channel: channel, size: 40),
          ],
        ),
      ),
    );
  }
}

/// Region segmented control + category chips.
class FilterBar extends StatelessWidget {
  const FilterBar({
    super.key,
    required this.region,
    required this.onRegion,
    required this.categories,
    required this.category,
    required this.onCategory,
  });

  final Region? region;
  final ValueChanged<Region?> onRegion;
  final List<Category> categories;
  final Category? category;
  final ValueChanged<Category?> onCategory;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<Region?>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: null, label: Text('ټول')),
            for (final r in Region.values)
              ButtonSegment(value: r, label: Text(r.label)),
          ],
          selected: {region},
          onSelectionChanged: (s) => onRegion(s.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('ټولې ډلې'),
              selected: category == null,
              onSelected: (_) => onCategory(null),
            ),
            for (final c in categories)
              ChoiceChip(
                label: Text(c.label),
                selected: category == c,
                onSelected: (_) => onCategory(category == c ? null : c),
              ),
          ],
        ),
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.pastel(0, isDark(context)),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: AppColors.pastelInk(0, isDark(context))),
          ),
          const SizedBox(height: 14),
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: 4),
            Text(message!, style: t.bodySmall, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

/// Two-part ring (TV + radio share of today's time), as in the reference.
class UsageRing extends StatelessWidget {
  const UsageRing({
    super.key,
    required this.tv,
    required this.radio,
    required this.goal,
    required this.center,
    this.size = 150,
  });

  final double tv;
  final double radio;
  final double goal;
  final Widget center;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          tv: tv,
          radio: radio,
          goal: goal,
          tvColor: Theme.of(context).colorScheme.primary,
          radioColor: AppColors.pastelInks[2],
          track: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        child: Center(child: center),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.tv,
    required this.radio,
    required this.goal,
    required this.tvColor,
    required this.radioColor,
    required this.track,
  });

  final double tv, radio, goal;
  final Color tvColor, radioColor, track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2 - stroke,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    final total = math.max(goal, tv + radio);
    if (total <= 0) return;
    const start = -math.pi / 2;
    final tvSweep = math.pi * 2 * tv / total;
    final radioSweep = math.pi * 2 * radio / total;
    if (tv > 0) {
      canvas.drawArc(rect, start, tvSweep, false, paint..color = tvColor);
    }
    if (radio > 0) {
      canvas.drawArc(
        rect,
        start + tvSweep + (tv > 0 ? 0.25 : 0),
        math.max(0.0, radioSweep - (tv > 0 ? 0.25 : 0)),
        false,
        paint..color = radioColor,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.tv != tv || old.radio != radio || old.goal != goal ||
      old.tvColor != tvColor;
}

/// Smooth two-line weekly chart (TV vs radio minutes per day).
class WeekChart extends StatelessWidget {
  const WeekChart({
    super.key,
    required this.labels,
    required this.tv,
    required this.radio,
  });

  final List<String> labels;
  final List<double> tv;
  final List<double> radio;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _WeekPainter(
        labels: labels,
        tv: tv,
        radio: radio,
        tvColor: scheme.primary,
        radioColor: AppColors.pastelInks[2],
        grid: scheme.outline,
        text: scheme.onSurfaceVariant,
        textDirection: Directionality.of(context),
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _WeekPainter extends CustomPainter {
  _WeekPainter({
    required this.labels,
    required this.tv,
    required this.radio,
    required this.tvColor,
    required this.radioColor,
    required this.grid,
    required this.text,
    required this.textDirection,
  });

  final List<String> labels;
  final List<double> tv, radio;
  final Color tvColor, radioColor, grid, text;
  final TextDirection textDirection;

  TextPainter _label(String s, double size) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(color: text, fontSize: size, fontFamily: 'Manrope'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0, bottom = 26.0, top = 8.0;
    final w = size.width - left - 8, h = size.height - bottom - top;
    final maxV = [...tv, ...radio, 10.0].reduce(math.max);
    final step = (maxV / 3).ceilToDouble().clamp(1, double.infinity);
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = top + h - h * (i * step) / (step * 3);
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      final tp = _label('${(i * step).round()}', 10.5);
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    final n = labels.length;
    // Oldest day on the visual start side (right in RTL).
    double xAt(int i) {
      final f = n == 1 ? 0.5 : i / (n - 1);
      return textDirection == TextDirection.rtl
          ? left + w - f * w
          : left + f * w;
    }

    for (var i = 0; i < n; i++) {
      final tp = _label(labels[i], 10.5);
      tp.paint(canvas, Offset(xAt(i) - tp.width / 2, top + h + 8));
    }
    void line(List<double> v, Color c, double width) {
      final pts = [
        for (var i = 0; i < v.length; i++)
          Offset(xAt(i), top + h - h * v[i] / (step * 3)),
      ];
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final p0 = pts[i - 1], p1 = pts[i];
        final mx = (p0.dx + p1.dx) / 2;
        path.cubicTo(mx, p0.dy, mx, p1.dy, p1.dx, p1.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
      final last = pts.last;
      canvas.drawCircle(last, 5, Paint()..color = c);
      canvas.drawCircle(last, 2.5, Paint()..color = Colors.white);
    }

    line(radio, radioColor, 2.4);
    line(tv, tvColor, 2.8);
  }

  @override
  bool shouldRepaint(_WeekPainter old) => true;
}

class LegendDot extends StatelessWidget {
  const LegendDot({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

String formatMinutes(int seconds) {
  final m = seconds ~/ 60;
  if (m < 60) return '$m';
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}
