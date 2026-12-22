import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app_state.dart';
import '../data/frequencies.dart';
import '../models.dart';
import '../platform/youtube_view.dart';
import '../theme.dart';
import '../widgets/record_sheets.dart';
import '../widgets/ui.dart';

/// Full player for the current channel. Opening it starts [channel]
/// unless it is already the one playing.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.state, required this.channel});

  final AppState state;
  final Channel channel;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    if (!state.isCurrent(widget.channel)) state.play(widget.channel);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final c = state.current ?? widget.channel;
        final t = Theme.of(context).textTheme;
        final related = (c.isTv ? state.tv : state.radio)
            .where((x) => x.id != c.id && x.region == c.region)
            .take(8)
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(c.isTv ? 'تلویزیون' : 'راډیو'),
            actions: [FavoriteButton(state: state, channel: c)],
          ),
          body: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 980;
              final media = state.mode == PlaybackMode.youtube
                  ? _youtube(context, c)
                  : c.isTv
                      ? _video(context, c)
                      : _radioArt(context, c);
              final info = _info(context, c);
              final list = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.region == Region.inside
                        ? 'نور د هېواد دننه'
                        : 'نور له بهر',
                    style: t.titleLarge,
                  ),
                  const SizedBox(height: 10),
                  Panel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < related.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ChannelRow(
                            state: state,
                            channel: related[i],
                            onOpen: () => state.play(related[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
              final pad = box.maxWidth < 600 ? 14.0 : 24.0;
              if (wide) {
                return SingleChildScrollView(
                  padding: EdgeInsets.all(pad),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          children: [media, const SizedBox(height: 16), info],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(flex: 2, child: list),
                    ],
                  ),
                );
              }
              return ListView(
                padding: EdgeInsets.all(pad),
                children: [
                  media,
                  const SizedBox(height: 16),
                  info,
                  const SizedBox(height: 20),
                  list,
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _overlay(BuildContext context, Channel c, {required bool onDark}) {
    final color = onDark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    switch (state.status) {
      case PlaybackStatus.loading:
        return CircularProgressIndicator(color: color);
      case PlaybackStatus.error:
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.portable_wifi_off_rounded, color: color, size: 36),
              const SizedBox(height: 8),
              Text(
                'دا خپرونه اوس نه چلېږي',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
              Text(
                'کېدای شي خپرونه ودرېدلې وي یا ستاسو شبکه یې بنده کړې وي.',
                style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: () => state.play(c),
                child: const Text('بیا هڅه'),
              ),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _youtube(BuildContext context, Channel c) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: YoutubeLiveView(
            key: ValueKey(c.youtubeChannelId),
            channelId: c.youtubeChannelId!,
          ),
        ),
      ),
    );
  }

  Widget _video(BuildContext context, Channel c) {
    final controller = state.videoController;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (controller != null)
                Video(controller: controller, controls: NoVideoControls),
              Center(child: _overlay(context, c, onDark: true)),
              const PositionedDirectional(
                top: 12,
                start: 12,
                child: LiveBadge(),
              ),
              if (controller != null)
                PositionedDirectional(
                  bottom: 8,
                  end: 8,
                  child: IconButton(
                    tooltip: 'ټوله پرده',
                    color: Colors.white,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _FullscreenVideo(controller: controller),
                      ),
                    ),
                    icon: const Icon(Icons.fullscreen_rounded),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _radioArt(BuildContext context, Channel c) {
    final dark = isDark(context);
    return Container(
      height: 280,
      decoration: BoxDecoration(
        color: AppColors.pastel(c.colorIndex, dark),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Stack(
        children: [
          const PositionedDirectional(top: 14, start: 14, child: LiveBadge()),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChannelLogo(c, size: 110),
                const SizedBox(height: 18),
                if (state.status == PlaybackStatus.playing)
                  _Bars(color: AppColors.pastelInk(c.colorIndex, dark))
                else
                  _overlay(context, c, onDark: false),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(BuildContext context, Channel c) {
    final t = Theme.of(context).textTheme;
    final accent = Theme.of(context).colorScheme.primary;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: t.headlineSmall),
                    Text(c.latinName, style: t.bodySmall),
                  ],
                ),
              ),
              Material(
                color: accent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: state.togglePlayPause,
                  child: SizedBox(
                    width: 60,
                    height: 60,
                    child: Icon(
                      state.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text(c.category.label)),
              Chip(label: Text(c.region.label)),
              if (c.frequency != null &&
                  !state.frequenciesOf(c).any((f) => f.label == c.frequency))
                Chip(label: Text(c.frequency!)),
              for (final l in c.languages) Chip(label: Text(l)),
              // Where it is on air: FM frequencies and satellite transponders.
              for (final f in {
                for (final f in state.frequenciesOf(c))
                  '${f.label} · ${_placeName(f)}',
              }.take(6))
                Chip(
                  avatar: Icon(
                    f.contains('FM')
                        ? Icons.sensors_rounded
                        : Icons.satellite_alt_rounded,
                    size: 18,
                  ),
                  label: Text(f),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _actions(context, c),
          if (state.mode == PlaybackMode.native) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.volume_down_rounded),
              Expanded(
                child: Slider(
                  value: state.volume,
                  max: 100,
                  onChanged: state.setVolume,
                ),
              ),
              const Icon(Icons.volume_up_rounded),
            ],
          ),
          ],
          if (state.mode == PlaybackMode.youtube)
            Text(
              'دا چینل د YouTube د رسمي پلیر له لارې ښودل کېږي. که چینل اوس '
              'ژوندی نه وي، YouTube «offline» ښيي.',
              style: t.bodySmall,
            ),
          if (!c.verified)
            Text(
              'یادونه: دا سټریم زموږ په وروستۍ ازموینه کې ونه موندل شو.',
              style: t.bodySmall,
            ),
        ],
      ),
    );
  }
}

extension on _PlayerScreenState {
  Widget _actions(BuildContext context, Channel c) {
    final sleep = state.sleepAt;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (c.recordable && !c.id.startsWith('rec-'))
          state.isRecording(c)
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD64545),
                  ),
                  onPressed: () {
                    for (final r in [...state.recordings]) {
                      if (r.channelId == c.id &&
                          r.status == RecordingStatus.recording) {
                        state.stopRecording(r);
                      }
                    }
                  },
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('ثبت ودروئ'),
                )
              : OutlinedButton.icon(
                  onPressed: () => showRecordSheet(context, state, c),
                  icon: const Icon(
                    Icons.fiber_manual_record_rounded,
                    color: Color(0xFFD64545),
                  ),
                  label: const Text('ثبت'),
                ),
        if (c.recordable && !c.id.startsWith('rec-'))
          OutlinedButton.icon(
            onPressed: () => showScheduleSheet(context, state, c),
            icon: const Icon(Icons.schedule_rounded),
            label: const Text('مهالوېش'),
          ),
        OutlinedButton.icon(
          onPressed: () => showSleepSheet(context, state),
          icon: const Icon(Icons.bedtime_rounded),
          label: Text(
            sleep == null
                ? 'د خوب وخت'
                : '${sleep.difference(DateTime.now()).inMinutes + 1} دقیقې',
          ),
        ),
        if (c.hasDirect && c.hasYoutube)
          OutlinedButton.icon(
            onPressed: state.switchSource,
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(
              state.mode == PlaybackMode.youtube ? 'مستقیم سټریم' : 'YouTube',
            ),
          ),
      ],
    );
  }
}

class _FullscreenVideo extends StatelessWidget {
  const _FullscreenVideo({required this.controller});

  final VideoController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: Video(controller: controller, controls: NoVideoControls),
          ),
          SafeArea(
            child: IconButton(
              tooltip: 'بېرته',
              color: Colors.white,
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.fullscreen_exit_rounded, size: 30),
            ),
          ),
        ],
      ),
    );
  }
}

/// Simple animated equaliser bars while radio plays.
class _Bars extends StatefulWidget {
  const _Bars({required this.color});

  final Color color;

  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const phases = [0.0, 0.3, 0.7, 0.15, 0.5, 0.85, 0.4, 0.05, 0.6];
    return SizedBox(
      height: 36,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final p in phases)
              Container(
                width: 6,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                height: 8 + 28 * (((_c.value + p) % 1.0) - 0.5).abs() * 2,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact bar for the channel that is playing, shown on every tab.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.state, required this.onOpen});

  final AppState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = state.current;
    if (c == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final status = switch (state.status) {
      PlaybackStatus.loading => 'نښلېږي…',
      PlaybackStatus.error => 'نه چلېږي — بیا هڅه وکړئ',
      PlaybackStatus.paused => 'ودرول شوی',
      _ => c.isTv ? 'ژوندی تلویزیون' : 'ژوندۍ راډیو',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Material(
        color: AppColors.rail,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Row(
              children: [
                ChannelLogo(c, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        style: t.titleMedium?.copyWith(color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        status,
                        style: t.bodySmall?.copyWith(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                if (state.status == PlaybackStatus.loading)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  IconButton(
                    tooltip: state.isPlaying ? 'ودروئ' : 'پیل کړئ',
                    color: Colors.white,
                    onPressed: state.togglePlayPause,
                    icon: Icon(
                      state.status == PlaybackStatus.error
                          ? Icons.refresh_rounded
                          : state.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                    ),
                  ),
                IconButton(
                  tooltip: 'بند یې کړئ',
                  color: Colors.white70,
                  onPressed: state.stop,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _placeName(Frequency f) {
  for (final p in provinces) {
    if (p.id == f.place) return p.name;
  }
  for (final s in satellites) {
    if (s.id == f.place) return '${s.name} ${s.position}';
  }
  return f.place;
}
