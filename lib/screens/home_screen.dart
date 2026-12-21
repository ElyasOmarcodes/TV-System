import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.state,
    required this.onOpenPlayer,
    required this.onOpenSearch,
    required this.onGoTab,
  });

  final AppState state;
  final OpenPlayer onOpenPlayer;
  final VoidCallback onOpenSearch;

  /// 1 = TV, 2 = Radio, 3 = Favorites.
  final ValueChanged<int> onGoTab;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                wide ? 28 : 18,
                22,
                wide ? 28 : 18,
                110,
              ),
              children: [
                _header(context),
                const SizedBox(height: 20),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: Column(
                          children: [
                            _hero(context),
                            const SizedBox(height: 18),
                            _stats(context, wide: true),
                            const SizedBox(height: 26),
                            _featured(context),
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            _radioPreview(context),
                            const SizedBox(height: 18),
                            _guide(context),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  _hero(context),
                  const SizedBox(height: 18),
                  _stats(context, wide: false),
                  const SizedBox(height: 26),
                  _featured(context),
                  const SizedBox(height: 26),
                  _radioPreview(context),
                ],
                const SizedBox(height: 26),
                _categories(context),
                const SizedBox(height: 26),
                _continueWatching(context),
                if (!wide) ...[const SizedBox(height: 26), _guide(context)],
              ],
            );
          },
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ټي وي سیستم', style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 2),
                  Text(
                    'ښه راغلاست! نن څه ګورئ او اورئ؟',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.pastel(1, isDark(context)),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'UI نمونه',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.pastelInk(1, isDark(context)),
                  fontFamily: 'Vazirmatn',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: onOpenSearch,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: theme.colorScheme.outline),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Text(
                  'چینل یا راډیو ولټوئ…',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFamily: 'Vazirmatn',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _hero(BuildContext context) {
    final channel = channels.first;
    final playing = state.isCurrent(channel.id) && state.isPlaying;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onOpenPlayer(MediaKind.tv, channel.id),
        child: SizedBox(
          height: 240,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PosterArt(
                letter: channel.letter,
                colorIndex: channel.colorIndex,
                bigLetterSize: 130,
              ),
              const PositionedDirectional(
                top: 16,
                start: 16,
                child: LiveBadge(),
              ),
              PositionedDirectional(
                start: 18,
                end: 18,
                bottom: 16,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'اوس ژوندی خپرېږي',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${channel.name} — ${channel.program}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'وروسته: ${channel.nextProgram}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    PlayCircleButton(
                      playing: playing,
                      size: 58,
                      onPressed: () =>
                          state.toggleItem(MediaKind.tv, channel.id),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stats(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    Widget stat({
      required int colorIndex,
      required IconData icon,
      required String value,
      required String label,
      VoidCallback? onTap,
    }) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.pastel(colorIndex, isDark(context)),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: AppColors.pastelInk(colorIndex, isDark(context)),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  value,
                  style: numeralStyle(
                    size: 24,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final statCards = <Widget>[
      stat(
        colorIndex: 0,
        icon: Icons.live_tv_rounded,
        value: '${channels.length}',
        label: 'ټلویزون چینلونه',
        onTap: () => onGoTab(1),
      ),
      stat(
        colorIndex: 2,
        icon: Icons.radio_rounded,
        value: '${stations.length}',
        label: 'راډیوګانې',
        onTap: () => onGoTab(2),
      ),
      stat(
        colorIndex: 1,
        icon: Icons.favorite_rounded,
        value: '${state.favoritesCount}',
        label: 'خوښې',
        onTap: () => onGoTab(3),
      ),
    ];

    final ringCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const RingProgress(
              value: 0.68,
              centerTop: '3.2h',
              centerBottom: 'نن کتل شوي',
              size: 88,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('نننۍ کتنه', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    'د ورځې موخې ۶۸٪ بشپړه شوې',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (wide) {
      return GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 2.15,
        children: [...statCards, ringCard],
      );
    }

    // Phone: three compact stat cards in a row, ring card full width below.
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < statCards.length; i++) ...[
                Expanded(child: statCards[i]),
                if (i != statCards.length - 1) const SizedBox(width: 12),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        ringCard,
      ],
    );
  }

  Widget _featured(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: 'مشهور چینلونه',
          actionLabel: 'ټول وګورئ',
          onAction: () => onGoTab(1),
        ),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 6,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final channel = channels[i];
              final dark = isDark(context);
              return SizedBox(
                width: 196,
                child: Card(
                  color: AppColors.pastel(channel.colorIndex, dark),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpenPlayer(MediaKind.tv, channel.id),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const LiveBadge(),
                              const Spacer(),
                              FavoriteButton(state: state, id: channel.id),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            channel.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppColors.pastelInk(
                                channel.colorIndex,
                                dark,
                              ),
                              fontFamily: 'Vazirmatn',
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            channel.program,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                size: 15,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                channel.viewers,
                                style: numeralStyle(
                                  size: 12,
                                  weight: FontWeight.w700,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _radioPreview(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: 'راډیوګانې',
          actionLabel: 'ټولې وګورئ',
          onAction: () => onGoTab(2),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  StationRow(
                    station: stations[i],
                    state: state,
                    onTap: () => onOpenPlayer(MediaKind.radio, stations[i].id),
                  ),
                  if (i != 3)
                    Divider(
                      height: 1,
                      indent: 76,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _categories(BuildContext context) {
    final icons = <String, IconData>{
      'خبرونه': Icons.newspaper_rounded,
      'سپورت': Icons.sports_soccer_rounded,
      'تفریح': Icons.movie_rounded,
      'ماشومان': Icons.child_care_rounded,
      'دیني': Icons.mosque_rounded,
    };
    final cats = tvCategories.skip(1).toList();
    return Column(
      children: [
        const SectionHeader(title: 'کټګورۍ'),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cats.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final cat = cats[i];
              final dark = isDark(context);
              return SizedBox(
                width: 118,
                child: Card(
                  color: AppColors.pastel(i, dark),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onGoTab(1),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            icons[cat] ?? Icons.category_rounded,
                            color: AppColors.pastelInk(i, dark),
                          ),
                          const Spacer(),
                          Text(
                            cat,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.pastelInk(i, dark),
                              fontFamily: 'Vazirmatn',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _continueWatching(BuildContext context) {
    return Column(
      children: [
        const SectionHeader(title: 'دوام ورکړئ'),
        SizedBox(
          height: 168,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: continueWatching.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final item = continueWatching[i];
              final channel = channelById(item.channelId);
              return SizedBox(
                width: 230,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpenPlayer(MediaKind.tv, channel.id),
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
                                bigLetterSize: 56,
                              ),
                              Center(
                                child: PlayCircleButton(
                                  playing:
                                      state.isCurrent(channel.id) &&
                                      state.isPlaying,
                                  size: 46,
                                  onPressed: () => state.toggleItem(
                                    MediaKind.tv,
                                    channel.id,
                                  ),
                                ),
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
                                '${channel.name} — ${channel.program}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: item.progress,
                                  minHeight: 6,
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  valueColor: AlwaysStoppedAnimation(
                                    state.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _guide(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const SectionHeader(title: 'نننۍ خپرونې'),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                for (var i = 0; i < guide.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            guide[i].time,
                            style: numeralStyle(
                              size: 14,
                              weight: FontWeight.w800,
                              color: guide[i].live
                                  ? state.accent
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: guide[i].live
                                ? state.accent
                                : theme.colorScheme.surfaceContainerHighest,
                            border: Border.all(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                guide[i].program,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                guide[i].channelName,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (guide[i].live) const LiveBadge(),
                      ],
                    ),
                  ),
                  if (i != guide.length - 1)
                    Divider(height: 1, color: theme.colorScheme.outline),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
