import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../captions/types.dart';
import 'theme.dart';

/// Channel logo, or its first letter on a pastel circle.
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
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: Colors.white,
        padding: EdgeInsets.all(size * 0.08),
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

/// Small coloured dot with a label: the state of a caption session.
class StateChip extends StatelessWidget {
  const StateChip(this.state, {super.key, this.message});

  final SessionState state;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final (color, text) = switch (state) {
      SessionState.listening => (AppColors.ok, 'ژوندی'),
      SessionState.starting => (AppColors.warn, 'پیلېږي…'),
      SessionState.reconnecting => (AppColors.warn, 'بیا نښلي…'),
      SessionState.error => (AppColors.live, 'ستونزه'),
      SessionState.idle || SessionState.stopped => (Theme.of(context).colorScheme.onSurfaceVariant, 'بند'),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
    ]);
  }
}

/// What the analyser hears.
class SceneIcon extends StatelessWidget {
  const SceneIcon(this.scene, {super.key});

  final AudioScene scene;

  @override
  Widget build(BuildContext context) {
    final (icon, tip) = switch (scene) {
      AudioScene.speech => (Icons.record_voice_over_rounded, 'خبرې'),
      AudioScene.music => (Icons.music_note_rounded, 'موسیقي'),
      AudioScene.phone => (Icons.phone_in_talk_rounded, 'تلیفوني اړیکه'),
      AudioScene.silence => (Icons.volume_off_rounded, 'چوپتیا'),
      AudioScene.unknown => (Icons.graphic_eq_rounded, 'اورېدل کېږي'),
    };
    return Tooltip(
      message: tip,
      child: Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

/// Audio level, -60…0 dBFS.
class LevelBar extends StatelessWidget {
  const LevelBar(this.db, {super.key, this.width = 36});

  final double db;
  final double width;

  @override
  Widget build(BuildContext context) {
    final v = ((db + 60) / 60).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: 6,
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(3)),
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: v,
        child: Container(
          decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(3)),
        ),
      ),
    );
  }
}

/// A short message at the bottom of the screen.
void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

String seconds(Duration d) {
  final s = d.inMilliseconds / 1000;
  return '${s.toStringAsFixed(s < 10 ? 1 : 0)} ث';
}

String clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
