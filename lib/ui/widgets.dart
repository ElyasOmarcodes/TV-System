import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../captions/session.dart';
import '../captions/types.dart';
import 'listenable.dart';
import 'theme.dart';

/// Channel logo, or its first letter on a pastel disc.
class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar(this.channel, {super.key, this.size = 44});

  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: pastelFor(channel.id, dark), shape: BoxShape.circle),
      child: Text(
        channel.name.characters.first,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
          color: pastelInkFor(channel.id, dark),
          height: 1.1,
        ),
      ),
    );
    final logo = channel.logo;
    if (logo == null) return letter;
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Palette.of(context).border),
      ),
      padding: EdgeInsets.all(size * 0.1),
      child: ClipOval(
        child: Image.network(
          logo,
          // Decode at display size: a 2000 px logo would cost ~16 MB.
          cacheWidth: px,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => letter,
        ),
      ),
    );
  }
}

/// A rounded panel with a hairline border (no shadow: cheap to paint).
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding, this.color, this.radius = 20, this.clip = false});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double radius;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    // A Material (not a decorated box), so list tiles and ink splashes
    // inside paint on it.
    return Material(
      color: color ?? Theme.of(context).colorScheme.surface,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: Palette.of(context).border),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// A coloured dot with a label: the state of a caption session.
class StatePill extends StatelessWidget {
  const StatePill(this.state, {super.key, this.dense = false});

  final SessionState state;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final (color, text) = switch (state) {
      SessionState.listening => (AppColors.ok, 'ژوندی'),
      SessionState.starting => (AppColors.warn, 'پیلېږي'),
      SessionState.reconnecting => (AppColors.warn, 'بیا نښلي'),
      SessionState.error => (AppColors.live, 'ستونزه'),
      SessionState.idle || SessionState.stopped => (Theme.of(context).colorScheme.onSurfaceVariant, 'بند'),
    };
    return AnimatedContainer(
      duration: Motion.medium,
      curve: Motion.enter,
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 1 : 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: dense ? 11 : 12, fontWeight: FontWeight.w700, color: color, height: 1.4)),
      ]),
    );
  }
}

/// A small label in a rounded box (latency, model, frequency).
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.icon, this.color, this.latin = false, this.tooltip});

  final String text;
  final IconData? icon;
  final Color? color;
  final bool latin;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(7)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 4)],
        Text(
          text,
          textDirection: latin ? TextDirection.ltr : null,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: c,
            height: 1.35,
            fontFamily: latin ? 'Manrope' : null,
          ),
        ),
      ]),
    );
    return tooltip == null ? tag : Tooltip(message: tooltip, child: tag);
  }
}

/// What the analyser hears.
class SceneIcon extends StatelessWidget {
  const SceneIcon(this.scene, {super.key, this.size = 16});

  final AudioScene scene;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, tip) = switch (scene) {
      AudioScene.speech => (Icons.record_voice_over_rounded, 'خبرې'),
      AudioScene.music => (Icons.music_note_rounded, 'موسیقي'),
      AudioScene.phone => (Icons.phone_in_talk_rounded, 'تلیفوني اړیکه'),
      AudioScene.silence => (Icons.volume_mute_rounded, 'چوپتیا'),
      AudioScene.unknown => (Icons.graphic_eq_rounded, 'اورېدل کېږي'),
    };
    return Tooltip(
      message: tip,
      child: AnimatedSwitcher(
        duration: Motion.medium,
        child: Icon(icon, key: ValueKey(scene), size: size, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Five bars that follow the loudness of a session (5 updates a second,
/// eased; no animation runs while the level does not change).
class LevelMeter extends StatelessWidget {
  const LevelMeter(this.session, {super.key, this.height = 14});

  final CaptionSession session;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final off = Palette.of(context).border;
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: ObservableListenable(session.meter),
        builder: (context, _) {
          final v = ((session.level + 60) / 54).clamp(0.0, 1.0);
          return SizedBox(
            height: height,
            child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 5; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 2),
                  // No implicit animation: 5 plain frames a second, not a
                  // running 60 fps tween after every update.
                  child: Container(
                    width: 3,
                    height: height * (0.35 + 0.13 * i),
                    decoration: BoxDecoration(
                      color: v > i / 5 + 0.04 ? scheme.primary : off,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

/// A child that fades and rises into place once, when it first appears.
///
/// With [enabled] false it shows the child at once; flipping it later
/// keeps the same widget tree (no rebuilt children, no second run).
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.offset = 10, this.enabled = true});

  final Widget child;
  final Duration delay;
  final double offset;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final total = Motion.slow + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: enabled ? 0 : 1, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Motion.enter),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * offset), child: child),
      ),
      child: child,
    );
  }
}

/// An icon, a title, a sentence and actions, centred.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.text, this.actions = const []});

  final IconData icon;
  final String title;
  final String? text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: FadeSlideIn(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: Palette.of(context).accentSoft, borderRadius: BorderRadius.circular(24)),
                child: Icon(icon, size: 34, color: scheme.primary),
              ),
              const SizedBox(height: 16),
              Text(title, style: t.titleMedium, textAlign: TextAlign.center),
              if (text != null) ...[
                const SizedBox(height: 6),
                Text(text!, textAlign: TextAlign.center, style: t.bodySmall?.copyWith(height: 1.7)),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// A title with an optional sentence under it, for the top of a page.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: t.headlineSmall),
          if (subtitle != null) Text(subtitle!, style: t.bodySmall),
        ]),
      ),
      ?trailing,
    ]);
  }
}

/// A short message at the bottom of the screen.
void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
}

String seconds(Duration d) {
  final s = d.inMilliseconds / 1000;
  return '${s.toStringAsFixed(s < 10 ? 1 : 0)} ث';
}

String clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

String hourMinute(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
