import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Mock player. Phase 1 has no real streaming; controls only drive UI state.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.state,
    required this.kind,
    required this.id,
  });

  final AppState state;
  final MediaKind kind;
  final String id;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late String _id = widget.id;
  String _quality = '720p';
  double _volume = 0.7;
  double _progress = 0.35;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    // Opening the player starts mock playback.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) state.play(widget.kind, _id);
    });
  }

  void _openRelated(String id) {
    setState(() => _id = id);
    state.play(widget.kind, id);
  }

  void _stepStation(int delta) {
    final index = stations.indexWhere((s) => s.id == _id);
    final next = stations[(index + delta) % stations.length];
    _openRelated(next.id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final isTv = widget.kind == MediaKind.tv;
        final title = isTv ? channelById(_id).name : stationById(_id).name;
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded),
              tooltip: 'شاته',
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(title),
            actions: [FavoriteButton(state: state, id: _id)],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  wide ? 28 : 18,
                  8,
                  wide ? 28 : 18,
                  32,
                ),
                children: [
                  if (isTv) _tvPlayer(context) else _radioPlayer(context),
                  const SizedBox(height: 20),
                  if (isTv) _tvInfo(context) else _radioInfo(context),
                  const SizedBox(height: 26),
                  SectionHeader(
                    title: isTv ? 'اړوند چینلونه' : 'نورې راډیوګانې',
                  ),
                  if (isTv)
                    _relatedChannels(context)
                  else
                    _relatedStations(context),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _tvPlayer(BuildContext context) {
    final channel = channelById(_id);
    final playing = state.isCurrent(_id) && state.isPlaying;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PosterArt(
                  letter: channel.letter,
                  colorIndex: channel.colorIndex,
                  bigLetterSize: 120,
                ),
                const PositionedDirectional(
                  top: 14,
                  start: 14,
                  child: LiveBadge(),
                ),
                Center(
                  child: PlayCircleButton(
                    playing: playing,
                    size: 72,
                    onPressed: () => state.toggleItem(MediaKind.tv, _id),
                  ),
                ),
                PositionedDirectional(
                  end: 14,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.rail.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _quality,
                      style: const TextStyle(
                        fontFamily: 'Manrope',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      '18:24',
                      style: numeralStyle(
                        size: 12,
                        weight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: _progress,
                        onChanged: (v) => setState(() => _progress = v),
                      ),
                    ),
                    Text(
                      '52:10',
                      style: numeralStyle(
                        size: 12,
                        weight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Icon(
                      _volume == 0
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    SizedBox(
                      width: 130,
                      child: Slider(
                        value: _volume,
                        onChanged: (v) => setState(() => _volume = v),
                      ),
                    ),
                    const Spacer(),
                    for (final q in ['1080p', '720p', '480p']) ...[
                      ChoiceChip(
                        label: Text(
                          q,
                          style: const TextStyle(fontFamily: 'Manrope'),
                        ),
                        selected: _quality == q,
                        onSelected: (_) => setState(() => _quality = q),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _radioPlayer(BuildContext context) {
    final station = stationById(_id);
    final playing = state.isCurrent(_id) && state.isPlaying;
    final dark = isDark(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Container(
              width: 190,
              height: 190,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.pastel(station.colorIndex, dark),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              child: Text(
                station.letter,
                style: TextStyle(
                  fontSize: 84,
                  fontWeight: FontWeight.w800,
                  color: AppColors.pastelInk(station.colorIndex, dark),
                  fontFamily: 'Vazirmatn',
                  height: 1,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Waveform(
              playing: playing,
              color: state.accent,
              bars: 26,
              height: 44,
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 34,
                  tooltip: 'مخکینۍ راډیو',
                  onPressed: () => _stepStation(1),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
                const SizedBox(width: 14),
                PlayCircleButton(
                  playing: playing,
                  size: 74,
                  onPressed: () => state.toggleItem(MediaKind.radio, _id),
                ),
                const SizedBox(width: 14),
                IconButton(
                  iconSize: 34,
                  tooltip: 'راتلونکې راډیو',
                  onPressed: () => _stepStation(-1),
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tvInfo(BuildContext context) {
    final channel = channelById(_id);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            LetterTile(
              letter: channel.letter,
              colorIndex: channel.colorIndex,
              size: 58,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(channel.name, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 2),
                  Text(
                    'اوس: ${channel.program} • وروسته: ${channel.nextProgram}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Text(
                  channel.viewers,
                  style: numeralStyle(
                    size: 17,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                Text('کتونکي', style: theme.textTheme.labelSmall),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _radioInfo(BuildContext context) {
    final station = stationById(_id);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            LetterTile(
              letter: station.letter,
              colorIndex: station.colorIndex,
              size: 58,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(station.name, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 2),
                  Text(
                    '${station.program} • ${station.category}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Text(
                  station.frequency,
                  textDirection: TextDirection.ltr,
                  style: numeralStyle(
                    size: 15,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                Text(
                  '${station.listeners} اورېدونکي',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _relatedChannels(BuildContext context) {
    final current = channelById(_id);
    final related = channels
        .where((c) => c.id != _id && c.category == current.category)
        .followedBy(
          channels.where((c) => c.id != _id && c.category != current.category),
        )
        .take(6)
        .toList();
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: related.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) => SizedBox(
          width: 170,
          child: ChannelCard(
            channel: related[i],
            state: state,
            onTap: () => _openRelated(related[i].id),
          ),
        ),
      ),
    );
  }

  Widget _relatedStations(BuildContext context) {
    final others = stations.where((s) => s.id != _id).take(5).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          children: [
            for (var i = 0; i < others.length; i++) ...[
              StationRow(
                station: others[i],
                state: state,
                onTap: () => _openRelated(others[i].id),
              ),
              if (i != others.length - 1)
                Divider(
                  height: 1,
                  indent: 76,
                  color: Theme.of(context).colorScheme.outline,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
