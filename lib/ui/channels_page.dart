import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import 'listenable.dart';
import 'player_pane.dart';
import 'theme.dart';
import 'widgets.dart';

/// All channels: search by name or FM frequency, TV or radio, favourites
/// first. On a wide window the player and its live text sit beside the
/// list (which folds away in theatre mode).
class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key});

  static const wide = 940.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= wide) {
        final listWidth = box.maxWidth >= 1400 ? 400.0 : 350.0;
        return ValueListenableBuilder<bool>(
          valueListenable: app.theatre,
          builder: (context, theatre, _) => Row(children: [
            AnimatedContainer(
              duration: Motion.slow,
              curve: Motion.enter,
              width: theatre ? 0 : listWidth,
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.centerStart,
                  minWidth: listWidth,
                  maxWidth: listWidth,
                  child: const Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(16, 16, 0, 16),
                    child: Panel(clip: true, child: ChannelList(openPlayer: false)),
                  ),
                ),
              ),
            ),
            const Expanded(
              child: Padding(padding: EdgeInsets.all(16), child: PlayerPane()),
            ),
          ]),
        );
      }
      return const Column(children: [
        Expanded(child: ChannelList(openPlayer: true, showTitle: true)),
        MiniPlayer(),
      ]);
    });
  }
}

enum _Filter { all, tv, radio, favourites }

class ChannelList extends StatefulWidget {
  const ChannelList({super.key, required this.openPlayer, this.onPick, this.showTitle = false});

  /// Push the player page on tap (narrow screens).
  final bool openPlayer;

  /// Pick a channel instead of playing it (the monitor's "add" sheet).
  final void Function(Channel)? onPick;

  /// A big page title above the search (phones).
  final bool showTitle;

  @override
  State<ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<ChannelList> {
  final _query = TextEditingController();
  _Filter _filter = _Filter.all;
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
    final favs = _app.settings.favourites.value;
    final kind = switch (_filter) {
      _Filter.tv => ChannelKind.tv,
      _Filter.radio => ChannelKind.radio,
      _ => null,
    };
    final r = _app.catalog.search(_query.text, kind: kind, favourites: favs);
    _channels = _filter == _Filter.favourites ? r.channels.where((c) => favs.contains(c.id)).toList() : r.channels;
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
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(14, widget.showTitle ? 14 : 14, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.onPick == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10, right: 2, left: 2),
              child: Row(children: [
                Expanded(child: Text('چینلونه', style: widget.showTitle ? t.headlineSmall : t.titleLarge)),
                Tag('${_channels.length}', latin: true),
              ]),
            ),
          TextField(
            controller: _query,
            onChanged: (_) => _update(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'نوم یا FM څپه، لکه 105.2',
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
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (f, label, icon) in [
                (_Filter.all, 'ټول', null),
                (_Filter.tv, 'تلویزیون', Icons.live_tv_rounded),
                (_Filter.radio, 'راډیو', Icons.radio_rounded),
                (_Filter.favourites, 'خوښ', Icons.star_rounded),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    avatar: icon == null ? null : Icon(icon, size: 16),
                    showCheckmark: false,
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                    selected: _filter == f,
                    onSelected: (_) {
                      _filter = f;
                      _update();
                    },
                  ),
                ),
            ]),
          ),
        ]),
      ),
      AnimatedSize(
        duration: Motion.medium,
        curve: Motion.enter,
        child: _fm.isEmpty ? const SizedBox(width: double.infinity) : _FmHits(_fm, onOpen: _tap),
      ),
      Expanded(
        child: _channels.isEmpty
            ? EmptyState(
                icon: _filter == _Filter.favourites ? Icons.star_outline_rounded : Icons.search_off_rounded,
                title: _filter == _Filter.favourites ? 'تر اوسه خوښ چینل نشته' : 'هېڅ ونه موندل شو',
                text: _filter == _Filter.favourites ? 'د هر چینل تر څنګ ستوری ☆ کېکاږئ.' : null,
              )
            : Scrollbar(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                  itemExtent: 70,
                  itemCount: _channels.length,
                  itemBuilder: (context, i) => ChannelTile(_channels[i], onTap: _tap, picking: widget.onPick != null),
                ),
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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.sensors_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 6),
          Text('په FM څپو کې', style: t.labelMedium),
        ]),
        const SizedBox(height: 4),
        for (final f in hits.take(6))
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: f.channelId == null || app.catalog.byId(f.channelId!)?.playable != true
                ? null
                : () => onOpen(app.catalog.byId(f.channelId!)!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              child: Row(children: [
                SizedBox(
                  width: 76,
                  child: Text(f.label,
                      textDirection: TextDirection.ltr, style: t.titleSmall?.copyWith(fontFamily: 'Manrope')),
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
                  color: f.channelId != null ? scheme.primary : scheme.onSurfaceVariant,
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
    final scheme = Theme.of(context).colorScheme;
    final sub = [
      if (channel.fm != null) channel.fm!,
      if (channel.latin.isNotEmpty) channel.latin,
      channel.langLabel,
    ].where((s) => s.isNotEmpty).join(' · ');
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, playing, _) {
        final on = !picking && playing?.id == channel.id;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            color: on ? Palette.of(context).accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onTap(channel),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 2, 6),
                child: Row(children: [
                  ChannelAvatar(channel, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Flexible(
                              child: Text(channel.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.titleSmall?.copyWith(color: on ? scheme.onPrimaryContainer : null)),
                            ),
                            const SizedBox(width: 6),
                            Icon(channel.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded,
                                size: 13, color: scheme.onSurfaceVariant),
                          ]),
                          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                        ]),
                  ),
                  if (on)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.graphic_eq_rounded, size: 20, color: scheme.primary),
                    ),
                  _CaptionDot(channel.id),
                  if (!picking)
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: app.settings.favourites,
                      builder: (context, favs, _) {
                        final fav = favs.contains(channel.id);
                        return IconButton(
                          tooltip: fav ? 'له خوښو لرې کړئ' : 'خوښ (پورته ښکاري)',
                          onPressed: () => app.settings.toggleFavourite(channel.id),
                          icon: AnimatedSwitcher(
                            duration: Motion.medium,
                            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                            child: Icon(
                              fav ? Icons.star_rounded : Icons.star_outline_rounded,
                              key: ValueKey(fav),
                              color: fav ? const Color(0xFFE0A100) : Palette.of(context).faint,
                            ),
                          ),
                        );
                      },
                    ),
                ]),
              ),
            ),
          ),
        );
      },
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
      builder: (context, _) => AnimatedSwitcher(
        duration: Motion.medium,
        child: hub.isOn(id)
            ? Padding(
                key: const ValueKey(true),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Tooltip(
                  message: 'ژوندی متن روان دی',
                  child: Icon(Icons.closed_caption_rounded, size: 20, color: Theme.of(context).colorScheme.primary),
                ),
              )
            : const SizedBox.shrink(key: ValueKey(false)),
      ),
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
      builder: (context, c, _) => AnimatedSize(
        duration: Motion.medium,
        curve: Motion.enter,
        child: c == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Panel(
                  clip: true,
                  radius: 18,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () =>
                          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(channel: c))),
                      child: SizedBox(
                        height: 64,
                        child: Row(children: [
                          const SizedBox(width: 10),
                          ChannelAvatar(c, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.name, style: Theme.of(context).textTheme.titleSmall, maxLines: 1),
                                  ValueListenableBuilder<PlayerStatus>(
                                    valueListenable: app.player.status,
                                    builder: (context, s, _) =>
                                        Text(statusText(s), style: Theme.of(context).textTheme.labelSmall),
                                  ),
                                ]),
                          ),
                          ValueListenableBuilder<PlayerStatus>(
                            valueListenable: app.player.status,
                            builder: (context, s, _) => IconButton(
                              onPressed: app.player.toggle,
                              icon: Icon(s == PlayerStatus.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                            ),
                          ),
                          IconButton(tooltip: 'بند', onPressed: app.player.stop, icon: const Icon(Icons.close_rounded)),
                          const SizedBox(width: 4),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

String statusText(PlayerStatus s) => switch (s) {
      PlayerStatus.loading => 'نښلېږي…',
      PlayerStatus.buffering => 'ډکېږي…',
      PlayerStatus.playing => 'روان',
      PlayerStatus.paused => 'درول شوی',
      PlayerStatus.error => 'نه چلېږي',
      PlayerStatus.idle => '',
    };

/// The player full screen on a phone.
class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key, required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(channel.name)),
      body: const SafeArea(top: false, child: PlayerPane(compact: true)),
    );
  }
}
