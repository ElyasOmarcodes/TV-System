import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import 'listenable.dart';
import 'player_pane.dart';
import 'widgets.dart';

/// All channels in one list: search by name or FM frequency, TV or radio,
/// favourites on top. On a wide window the player sits beside the list.
class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key});

  static const wide = 900.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= wide) {
        return Row(children: [
          SizedBox(width: box.maxWidth >= 1300 ? 420 : 360, child: const ChannelList(openPlayer: false)),
          const VerticalDivider(width: 1),
          const Expanded(child: PlayerPane()),
        ]);
      }
      return const Column(children: [
        Expanded(child: ChannelList(openPlayer: true)),
        MiniPlayer(),
      ]);
    });
  }
}

class ChannelList extends StatefulWidget {
  const ChannelList({super.key, required this.openPlayer, this.onPick});

  /// Push the player page on tap (narrow screens).
  final bool openPlayer;

  /// Pick a channel instead of playing it (the monitor's "add" sheet).
  final void Function(Channel)? onPick;

  @override
  State<ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<ChannelList> {
  final _query = TextEditingController();
  ChannelKind? _kind;
  late AppServices _app;
  List<Channel> _channels = const [];
  List<FmEntry> _fm = const [];

  @override
  void initState() {
    super.initState();
    _app = AppScope.of(context);
    _app.catalog.addListener(_update);
    _app.settings.favourites.addListener(_update);
    _search();
  }

  @override
  void dispose() {
    _app.catalog.removeListener(_update);
    _app.settings.favourites.removeListener(_update);
    _query.dispose();
    super.dispose();
  }

  /// Filtering runs when the query or data change, never in build.
  void _update() => setState(_search);

  void _search() {
    final r = _app.catalog.search(_query.text, kind: _kind, favourites: _app.settings.favourites.value);
    _channels = r.channels;
    _fm = r.fm;
  }

  void _tap(Channel c) {
    final pick = widget.onPick;
    if (pick != null) return pick(c);
    if (_app.player.current.value?.id != c.id) _app.player.play(c);
    if (widget.openPlayer) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(channel: c)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fm = _fm;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: TextField(
          controller: _query,
          onChanged: (_) => _update(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'نوم یا FM څپه ولیکئ، لکه 105.2',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'پاک',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _query.clear();
                      _update();
                    },
                  ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (k, label) in [(null, 'ټول'), (ChannelKind.tv, 'تلویزیون'), (ChannelKind.radio, 'راډیو')])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(label),
                      visualDensity: VisualDensity.compact,
                      selected: _kind == k,
                      onSelected: (_) {
                        _kind = k;
                        _update();
                      },
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(width: 6),
          Text('${_channels.length}', style: Theme.of(context).textTheme.labelMedium),
        ]),
      ),
      if (fm.isNotEmpty) _FmHits(fm, onOpen: _tap),
      const SizedBox(height: 4),
      Expanded(
        child: _channels.isEmpty
            ? Center(child: Text('هېڅ ونه موندل شو', style: Theme.of(context).textTheme.bodySmall))
            : ListView.builder(
                itemExtent: 68,
                itemCount: _channels.length,
                itemBuilder: (context, i) => ChannelTile(_channels[i], onTap: _tap, picking: widget.onPick != null),
              ),
      ),
    ]);
  }
}

/// FM frequencies matching a typed number.
class _FmHits extends StatelessWidget {
  const _FmHits(this.hits, {required this.onOpen});

  final List<FmEntry> hits;
  final void Function(Channel) onOpen;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('په FM څپو کې', style: t.labelMedium),
        for (final f in hits.take(6))
          InkWell(
            onTap: f.channelId == null || app.catalog.byId(f.channelId!)?.playable != true
                ? null
                : () => onOpen(app.catalog.byId(f.channelId!)!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(
                  width: 78,
                  child: Text(f.label,
                      textDirection: TextDirection.ltr,
                      style: t.titleSmall?.copyWith(fontFamily: 'Manrope')),
                ),
                Expanded(
                  child: Text(
                    '${f.name} — ${app.catalog.provinces[f.place] ?? f.place}${f.unconfirmed ? ' (نه دی تایید)' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall,
                  ),
                ),
                Icon(
                  f.channelId != null ? Icons.play_circle_rounded : Icons.cloud_off_rounded,
                  size: 20,
                  color: f.channelId != null
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class ChannelTile extends StatelessWidget {
  const ChannelTile(this.channel, {super.key, required this.onTap, this.picking = false});

  final Channel channel;
  final void Function(Channel) onTap;
  final bool picking;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final sub = [
      if (channel.fm != null) channel.fm!,
      if (channel.latin.isNotEmpty) channel.latin,
      channel.langLabel,
    ].where((s) => s.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () => onTap(channel),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
        child: Row(children: [
          ChannelAvatar(channel),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                ),
                const SizedBox(width: 6),
                Icon(channel.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded,
                    size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ]),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            ]),
          ),
          _NowPlaying(channel.id),
          _CaptionDot(channel.id),
          if (!picking)
            ValueListenableBuilder<Set<String>>(
              valueListenable: app.settings.favourites,
              builder: (context, favs, _) {
                final fav = favs.contains(channel.id);
                return IconButton(
                  tooltip: fav ? 'له خوښو لرې کړئ' : 'خوښ (پورته ښکاري)',
                  onPressed: () => app.settings.toggleFavourite(channel.id),
                  icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: fav ? const Color(0xFFE0A100) : null),
                );
              },
            ),
        ]),
      ),
    );
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, c, _) => c?.id == id
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.graphic_eq_rounded, size: 20, color: Theme.of(context).colorScheme.primary),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _CaptionDot extends StatelessWidget {
  const _CaptionDot(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return ListenableBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) => hub.isOn(id)
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.closed_caption_rounded, size: 20, color: Theme.of(context).colorScheme.primary),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// The playing channel at the bottom of the list (narrow screens).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, c, _) {
        if (c == null) return const SizedBox.shrink();
        return Material(
          color: Theme.of(context).colorScheme.surface,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(channel: c))),
            child: Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).dividerColor))),
              child: Row(children: [
                ChannelAvatar(c, size: 40),
                const SizedBox(width: 12),
                Expanded(child: Text(c.name, style: Theme.of(context).textTheme.titleSmall, maxLines: 1)),
                ValueListenableBuilder<PlayerStatus>(
                  valueListenable: app.player.status,
                  builder: (context, s, _) => IconButton(
                    onPressed: app.player.toggle,
                    icon: Icon(s == PlayerStatus.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                ),
                IconButton(tooltip: 'بند', onPressed: app.player.stop, icon: const Icon(Icons.close_rounded)),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The player full screen on a phone.
class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key, required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(channel.name)),
      body: const SafeArea(top: false, child: PlayerPane()),
    );
  }
}
