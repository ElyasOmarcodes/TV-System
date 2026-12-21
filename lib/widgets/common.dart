import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';

bool isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.magenta,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          const Text(
            'LIVE',
            style: TextStyle(
              fontFamily: 'Manrope',
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pastel initial-letter tile (no logos in phase 1).
class LetterTile extends StatelessWidget {
  const LetterTile({
    super.key,
    required this.letter,
    required this.colorIndex,
    this.size = 52,
    this.radius = 18,
  });

  final String letter;
  final int colorIndex;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.pastel(colorIndex, dark),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
          color: AppColors.pastelInk(colorIndex, dark),
          fontFamily: 'Vazirmatn',
          height: 1,
        ),
      ),
    );
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.state, required this.id});

  final AppState state;
  final String id;

  @override
  Widget build(BuildContext context) {
    final fav = state.isFavorite(id);
    return IconButton(
      tooltip: 'خوښه',
      visualDensity: VisualDensity.compact,
      onPressed: () => state.toggleFavorite(id),
      icon: Icon(
        fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        size: 22,
        color: fav
            ? state.accent
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Gradient "poster" placeholder built from shapes (mock artwork).
class PosterArt extends StatelessWidget {
  const PosterArt({
    super.key,
    required this.letter,
    required this.colorIndex,
    this.bigLetterSize = 92,
  });

  final String letter;
  final int colorIndex;
  final double bigLetterSize;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final base = AppColors.pastel(colorIndex, dark);
    final ink = AppColors.pastelInk(colorIndex, dark);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  base,
                  Color.alphaBlend(
                    AppColors.magenta.withValues(alpha: dark ? 0.28 : 0.16),
                    base,
                  ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: -36,
            top: -36,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: dark ? 0.08 : 0.35),
              ),
            ),
          ),
          PositionedDirectional(
            start: -24,
            bottom: -52,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ink.withValues(alpha: 0.12),
              ),
            ),
          ),
          Center(
            child: Text(
              letter,
              style: TextStyle(
                fontSize: bigLetterSize,
                fontWeight: FontWeight.w800,
                color: ink.withValues(alpha: 0.55),
                fontFamily: 'Vazirmatn',
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated waveform bars; animates only while [playing].
class Waveform extends StatefulWidget {
  const Waveform({
    super.key,
    required this.playing,
    required this.color,
    this.bars = 14,
    this.height = 26,
  });

  final bool playing;
  final Color color;
  final int bars;
  final double height;

  @override
  State<Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<Waveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(Waveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _barHeight(int i, double t) {
    final base = 0.35 + 0.3 * math.sin(i * 1.7).abs();
    if (!widget.playing) return base * widget.height;
    final wave = 0.5 + 0.5 * math.sin(t * math.pi * 2 + i * 0.9);
    return (0.25 + 0.75 * wave * base + 0.2 * wave) * widget.height;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return SizedBox(
          height: widget.height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.bars; i++) ...[
                Container(
                  width: 3.5,
                  height: _barHeight(
                    i,
                    _controller.value,
                  ).clamp(4, widget.height),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                if (i != widget.bars - 1) const SizedBox(width: 3),
              ],
            ],
          ),
        );
      },
    );
  }
}

class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<String> categories;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final cat = categories[i];
          final active = cat == selected;
          return ChoiceChip(
            label: Text(cat),
            selected: active,
            onSelected: (_) => onSelected(cat),
            selectedColor: AppColors.pastel(0, dark),
            backgroundColor: Theme.of(context).colorScheme.surface,
            side: BorderSide(
              color: active
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.outline,
            ),
            labelStyle: TextStyle(
              fontFamily: 'Vazirmatn',
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              color: active
                  ? AppColors.pastelInk(0, dark)
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          );
        },
      ),
    );
  }
}

/// Ring progress like the reference's kcal ring.
class RingProgress extends StatelessWidget {
  const RingProgress({
    super.key,
    required this.value,
    required this.centerTop,
    required this.centerBottom,
    this.size = 104,
  });

  final double value;
  final String centerTop;
  final String centerBottom;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _RingPainter(
              value: value,
              track: dark ? AppColors.darkBorder : const Color(0xFFF0E3EA),
              progress: AppColors.magenta,
              second: const Color(0xFF1FA8A0),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  centerTop,
                  style: numeralStyle(
                    size: 19,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                Text(
                  centerBottom,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.track,
    required this.progress,
    required this.second,
  });

  final double value;
  final Color track;
  final Color progress;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2 + 2);
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, trackPaint);

    final sweep = math.pi * 2 * value.clamp(0, 1);
    final firstPaint = Paint()
      ..color = progress
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, -math.pi / 2, sweep * 0.72, false, firstPaint);

    final secondPaint = Paint()
      ..color = second
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      arcRect,
      -math.pi / 2 + sweep * 0.72 + 0.08,
      sweep * 0.28,
      false,
      secondPaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.track != track;
}

class PlayCircleButton extends StatelessWidget {
  const PlayCircleButton({
    super.key,
    required this.playing,
    required this.onPressed,
    this.size = 46,
    this.filled = true,
  });

  final bool playing;
  final VoidCallback onPressed;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Material(
      color: filled ? accent : Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: filled ? Colors.white : accent,
            size: size * 0.55,
          ),
        ),
      ),
    );
  }
}

/// Grid card for a TV channel.
class ChannelCard extends StatelessWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.state,
    required this.onTap,
  });

  final Channel channel;
  final AppState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PosterArt(
                    letter: channel.letter,
                    colorIndex: channel.colorIndex,
                    bigLetterSize: 64,
                  ),
                  const PositionedDirectional(
                    top: 10,
                    start: 10,
                    child: LiveBadge(),
                  ),
                  PositionedDirectional(
                    top: 2,
                    end: 2,
                    child: FavoriteButton(state: state, id: channel.id),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    channel.program,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.visibility_outlined,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        channel.viewers,
                        style: numeralStyle(
                          size: 12,
                          weight: FontWeight.w700,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          channel.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// List row for a radio station.
class StationRow extends StatelessWidget {
  const StationRow({
    super.key,
    required this.station,
    required this.state,
    required this.onTap,
    this.showFavorite = true,
  });

  final Station station;
  final AppState state;
  final VoidCallback onTap;
  final bool showFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = state.isCurrent(station.id);
    final playing = current && state.isPlaying;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            LetterTile(letter: station.letter, colorIndex: station.colorIndex),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          station.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        station.frequency,
                        textDirection: TextDirection.ltr,
                        style: numeralStyle(
                          size: 11.5,
                          weight: FontWeight.w700,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    station.program,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Waveform(
              playing: playing,
              color: current
                  ? state.accent
                  : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
              bars: 9,
              height: 22,
            ),
            const SizedBox(width: 10),
            PlayCircleButton(
              playing: playing,
              size: 42,
              onPressed: () => state.toggleItem(MediaKind.radio, station.id),
            ),
            if (showFavorite) FavoriteButton(state: state, id: station.id),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 150,
                  height: 150,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.pastel(0, dark),
                  ),
                ),
                PositionedDirectional(
                  end: 6,
                  top: 10,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.pastel(2, dark),
                    ),
                  ),
                ),
                Icon(icon, size: 64, color: AppColors.pastelInk(0, dark)),
              ],
            ),
            const SizedBox(height: 20),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
