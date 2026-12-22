import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import '../captions/session.dart';
import 'brand.dart';
import 'channel_info.dart';
import 'glass.dart';
import 'listenable.dart';
import 'player_pane.dart';
import 'theme.dart';
import 'widgets.dart';

/// All channels: search by name or FM frequency, TV or radio, favourites
/// first. On a wide window the player and its live text stand beside the
/// list (which folds away in theatre mode).
class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key});

  static const wide = 900.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < wide) return ChannelBrowser(onOpen: (c) => _openOnPhone(context, c), home: true);
      final listWidth = box.maxWidth >= 1300 ? 380.0 : 330.0;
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
                child: ChannelBrowser(onOpen: app.open),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(theatre ? 14 : 2, 14, 14, 14),
              child: const PlayerPane(),
            ),
          ),
        ]),
      );
    });
  }
}

void _openOnPhone(BuildContext context, Channel c) {
  FocusManager.instance.primaryFocus?.unfocus();
  AppScope.of(context).open(c);
  PlayerPage.open(context);
}

enum _Filter { all, tv, radio, favourites, pashto, dari }

class ChannelBrowser extends StatefulWidget {
  const ChannelBrowser({super.key, required this.onOpen, this.home = false, this.picking = false});

  final void Function(Channel) onOpen;

  /// The first page of a phone: with the name of the app and a big card of
  /// what is on.
  final bool home;

  /// Choosing a channel for something else than playing it.
  final bool picking;

  @override
  State<ChannelBrowser> createState() => _ChannelBrowserState();
}

class _ChannelBrowserState extends State<ChannelBrowser> {
  final _query = TextEditingController();
  _Filter _filter = _Filter.all;
  late final AppServices _app = AppScope.of(context);
  List<Channel> _channels = const [];
  List<FmEntry> _fm = const [];

  @override
  void initState() {
    super.initState();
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
    _channels = switch (_filter) {
      _Filter.favourites => [for (final c in r.channels) if (favs.contains(c.id)) c],
      _Filter.pashto => [for (final c in r.channels) if (c.langs.contains('ps')) c],
      _Filter.dari => [for (final c in r.channels) if (c.langs.contains('fa')) c],
      _ => r.channels,
    };
    _fm = r.fm;
  }

  @override
  Widget build(BuildContext context) {
    // Rows of tiles on a phone, a list beside the player.
    final grid = widget.home;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (widget.home) ...[
          const SliverToBoxAdapter(child: _Greeting()),
          const SliverToBoxAdapter(child: _NowCard()),
        ],
        SliverPersistentHeader(
          pinned: true,
          delegate: _SearchBar(
            child: _SearchField(_query, onChanged: _update, filter: _filter, count: _channels.length, onFilter: (f) {
              buzz(context);
              _filter = f;
              _update();
            }),
          ),
        ),
        if (_fm.isNotEmpty) SliverToBoxAdapter(child: _FmHits(_fm, onOpen: widget.onOpen)),
        if (_channels.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 30),
              child: EmptyState(
                icon: _filter == _Filter.favourites ? Icons.star_outline_rounded : Icons.search_off_rounded,
                title: _filter == _Filter.favourites ? 'تر اوسه خوښ چینل نشته' : 'هېڅ ونه موندل شو',
                text: _filter == _Filter.favourites
                    ? 'یو چینل ونیسئ او د ستوري ☆ تڼۍ کېکاږئ؛ بیا به تل دلته وي.'
                    : 'بل نوم یا د FM څپه، لکه 105.2، ولیکئ.',
              ),
            ),
          )
        else if (grid)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 128,
                mainAxisExtent: 132,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: _channels.length,
              itemBuilder: (context, i) => _Tile(_channels[i], onOpen: widget.onOpen),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
            sliver: SliverFixedExtentList.builder(
              itemExtent: 66,
              itemCount: _channels.length,
              itemBuilder: (context, i) => ChannelRow(_channels[i], onOpen: widget.onOpen, picking: widget.picking),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ],
    );
  }
}

class _SearchBar extends SliverPersistentHeaderDelegate {
  const _SearchBar({required this.child});
  final Widget child;

  @override
  double get minExtent => 116;
  @override
  double get maxExtent => 116;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: child);

  @override
  bool shouldRebuild(_SearchBar old) => true;
}

class _SearchField extends StatelessWidget {
  const _SearchField(this.query, {required this.onChanged, required this.filter, required this.onFilter, required this.count});

  final TextEditingController query;
  final VoidCallback onChanged;
  final _Filter filter;
  final ValueChanged<_Filter> onFilter;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: SizedBox(
          height: 48,
          child: TextField(
            controller: query,
            onChanged: (_) => onChanged(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'په $count چینلونو کې لټون: نوم یا FM، لکه 105.2',
              contentPadding: EdgeInsets.zero,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'پاک',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        query.clear();
                        onChanged();
                      },
                    ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          children: [
            for (final (f, label, icon) in const [
              (_Filter.all, 'ټول', Icons.apps_rounded),
              (_Filter.tv, 'تلویزیون', Icons.live_tv_rounded),
              (_Filter.radio, 'راډیو', Icons.radio_rounded),
              (_Filter.favourites, 'خوښ', Icons.star_rounded),
              (_Filter.pashto, 'پښتو', Icons.translate_rounded),
              (_Filter.dari, 'دري', Icons.translate_rounded),
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: _Chip(label, icon, on: filter == f, onTap: () => onFilter(f)),
              ),
          ],
        ),
      ),
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.icon, {required this.on, required this.onTap});
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = on ? scheme.onPrimary : scheme.onSurface;
    return Pressable(
      scale: 0.94,
      selected: on,
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: on ? scheme.primary : scheme.surface,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: on ? ink : scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: ink)),
        ]),
      ),
    );
  }
}

/// The name of the app and how many texts are being written.
class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 4),
      child: Row(children: [
        const AppLogo(size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(appName, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900, height: 1.25)),
            Text(appSlogan, style: t.bodySmall),
          ]),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: AppScope.of(context).settings.autoCaptions,
          builder: (context, on, _) => IconButton(
            tooltip: on ? 'ژوندی متن د هر چینل سره پخپله پیلېږي' : 'ژوندی متن پخپله نه پیلېږي',
            onPressed: () {
              AppScope.of(context).settings.autoCaptions.value = !on;
              toast(context, on ? 'ژوندی متن به پخپله نه پیلېږي' : 'ژوندی متن به د هر چینل سره پخپله پیل شي');
            },
            icon: Icon(on ? Icons.subtitles_rounded : Icons.subtitles_off_outlined,
                color: on ? Theme.of(context).colorScheme.primary : null),
          ),
        ),
      ]),
    );
  }
}

/// What is on, with the words being said; or the channel heard last.
class _NowCard extends StatelessWidget {
  const _NowCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.player.current, app.catalog]),
      builder: (context, _) {
        final now = app.player.current.value;
        final last = app.settings.lastChannel.value;
        final c = now ?? (last == null ? null : app.catalog.byId(last)) ?? app.catalog.byId('radio-rta');
        if (c == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Pressable(
            scale: 0.98,
            onDown: () => app.player.warm(c),
            onTap: () => _openOnPhone(context, c),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [Color(0xFF3B5BEF), AppColors.lapis, AppColors.lapisDeep],
                ),
              ),
              child: Row(children: [
                ChannelAvatar(c, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(now == null ? (last == null ? 'له دې یې پیل کړئ' : 'بېرته یې واورئ') : 'اوس روان',
                        style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                    if (now != null) _Saying(c.id) else if (c.fm != null)
                      Text(c.fm!, style: const TextStyle(color: Colors.white70, fontFamily: 'Manrope')),
                  ]),
                ),
                const SizedBox(width: 10),
                if (now != null)
                  const PlayButton(size: 48, flat: true)
                else
                  Pressable(
                    label: 'چلول',
                    onDown: () => app.player.warm(c),
                    onTap: () => app.open(c),
                    child: const SizedBox.square(
                      dimension: 48,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: Icon(Icons.play_arrow_rounded, color: AppColors.lapis, size: 30),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The words being said on a channel, in one or two white lines.
class _Saying extends StatelessWidget {
  const _Saying(this.id);
  final String id;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    const style = TextStyle(color: Colors.white, fontSize: 13.5, height: 1.55);
    return ListenableBuilder(
      listenable: Listenable.merge([ObservableListenable(app.hub), app.player.status]),
      builder: (context, _) {
        final s = app.hub.sessionOf(id);
        if (s == null) return Text(statusText(app.player.status.value), style: style);
        return ListenableBuilder(
          listenable: ObservableListenable(s),
          builder: (context, _) => Text(
            lastWords(s, 74) ?? statusText(app.player.status.value),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
      },
    );
  }
}

/// The newest words of a session, whole words, at most [max] letters.
String? lastWords(CaptionSession s, int max) {
  final v = s.view;
  final lines = s.captions.lines;
  var t = v.said;
  if (t.isEmpty && v.lines > 0 && v.lines <= lines.length) t = lines[v.lines - 1].text;
  if (t.isEmpty) return null;
  if (t.length <= max) return t;
  final cut = t.indexOf(' ', t.length - max);
  return '… ${t.substring(cut < 0 ? t.length - max : cut + 1)}';
}

/// A channel as a tile (phones): picture, name, frequency.
class _Tile extends StatelessWidget {
  const _Tile(this.c, {required this.onOpen});
  final Channel c;
  final void Function(Channel) onOpen;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tile = Column(children: [
      const SizedBox(height: 10),
      Stack(clipBehavior: Clip.none, children: [
        ChannelAvatar(c, size: 60),
        PositionedDirectional(bottom: -4, end: -4, child: _CaptionMark(c.id)),
        ValueListenableBuilder<Set<String>>(
          valueListenable: app.settings.favourites,
          builder: (context, favs, _) => !favs.contains(c.id)
              ? const SizedBox.shrink()
              : const PositionedDirectional(
                  top: -5, start: -5, child: Icon(Icons.star_rounded, size: 19, color: AppColors.saffron)),
        ),
      ]),
      const SizedBox(height: 7),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(c.name,
            maxLines: c.fm == null ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: t.labelLarge?.copyWith(height: 1.3, fontSize: 12.5)),
      ),
      if (c.fm != null)
        Text(c.fm!,
            textDirection: TextDirection.ltr,
            style: t.labelSmall?.copyWith(fontFamily: 'Manrope', color: scheme.onSurfaceVariant)),
    ]);
    return Pressable(
      scale: 0.95,
      onDown: () => app.player.warm(c),
      onTap: () => onOpen(c),
      onLongPress: () {
        buzz(context);
        showChannelInfo(context, c);
      },
      child: ValueListenableBuilder<Channel?>(
        valueListenable: app.player.current,
        builder: (context, now, child) => DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: now?.id == c.id ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: child,
        ),
        child: SizedBox.expand(child: tile),
      ),
    );
  }
}

/// A channel as a row (beside the player, and when choosing one).
class ChannelRow extends StatelessWidget {
  const ChannelRow(this.channel, {super.key, required this.onOpen, this.picking = false});

  final Channel channel;
  final void Function(Channel) onOpen;
  final bool picking;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final sub = [
      channel.isRadio ? 'راډیو' : 'تلویزیون',
      if (channel.fm != null) channel.fm!,
      channel.langLabel,
    ].where((s) => s.isNotEmpty).join(' · ');
    final row = Row(children: [
      ChannelAvatar(channel, size: 46),
      const SizedBox(width: 12),
      Expanded(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
        ]),
      ),
      _CaptionMark(channel.id),
      if (!picking) ...[
        IconButton(
          tooltip: 'د سټېشن معلومات',
          visualDensity: VisualDensity.compact,
          onPressed: () => showChannelInfo(context, channel),
          icon: Icon(Icons.info_outline_rounded, size: 20, color: Palette.of(context).faint),
        ),
        FavouriteButton(channel),
      ],
    ]);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, playing, child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: !picking && playing?.id == channel.id ? Palette.of(context).accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onHover: picking ? null : (v) => v ? app.player.warm(channel) : null,
            onTapDown: picking ? null : (_) => app.player.warm(channel),
            onTap: () => onOpen(channel),
            hoverColor: scheme.surface,
            child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 2, 6), child: child),
          ),
        ),
      ),
      child: row,
    );
  }
}

/// This channel's text is being written.
class _CaptionMark extends StatelessWidget {
  const _CaptionMark(this.id);
  final String id;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return ListenableBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) => !hub.isOn(id)
          ? const SizedBox.shrink()
          : Tooltip(
              message: 'ژوندی متن روان دی',
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(8)),
                child: Icon(Icons.subtitles_rounded, size: 14, color: Theme.of(context).colorScheme.onPrimary),
              ),
            ),
    );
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
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.sensors_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 6),
          Text('په FM څپو کې', style: t.labelMedium),
        ]),
        const SizedBox(height: 4),
        for (final f in hits.take(8))
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: f.channelId == null || app.catalog.byId(f.channelId!)?.playable != true
                ? null
                : () => onOpen(app.catalog.byId(f.channelId!)!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(children: [
                SizedBox(
                  width: 76,
                  child: Text(f.label, textDirection: TextDirection.ltr, style: t.titleSmall?.copyWith(fontFamily: 'Manrope')),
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

/// What is on, above the bar of a phone, on every page but the first.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  static const height = 58.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, c, _) {
        if (c == null) return const SizedBox.shrink();
        final t = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Glass(
            radius: height / 2,
            child: InkWell(
              onTap: () => PlayerPage.open(context),
              child: SizedBox(
                height: height,
                child: Row(children: [
                  const SizedBox(width: 9),
                  ChannelAvatar(c, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name, style: t.titleSmall?.copyWith(height: 1.3), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ValueListenableBuilder<PlayerStatus>(
                        valueListenable: app.player.status,
                        builder: (context, s, _) => Text(statusText(s), style: t.labelSmall?.copyWith(height: 1.3)),
                      ),
                    ]),
                  ),
                  const PlayButton(size: 42),
                  IconButton(tooltip: 'بند', onPressed: app.player.stop, icon: const Icon(Icons.close_rounded, size: 20)),
                  const SizedBox(width: 2),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
