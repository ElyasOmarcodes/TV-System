import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.state,
    required this.onOpenPlayer,
  });

  final AppState state;
  final OpenPlayer onOpenPlayer;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setQuery(String value) {
    setState(() => _query = value.trim());
  }

  @override
  Widget build(BuildContext context) {
    final q = _query;
    final channelResults = q.isEmpty
        ? const <Channel>[]
        : channels
              .where(
                (c) =>
                    c.name.contains(q) ||
                    c.program.contains(q) ||
                    c.category.contains(q),
              )
              .toList();
    final stationResults = q.isEmpty
        ? const <Station>[]
        : stations
              .where(
                (s) =>
                    s.name.contains(q) ||
                    s.program.contains(q) ||
                    s.category.contains(q),
              )
              .toList();

    return ListenableBuilder(
      listenable: widget.state,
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
                Text('لټون', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  onChanged: _setQuery,
                  onSubmitted: widget.state.addRecentSearch,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'چینل، راډیو یا خپرونه ولټوئ…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _controller.clear();
                              _setQuery('');
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 22),
                if (q.isEmpty) ...[
                  const SectionHeader(title: 'وروستي لټونونه'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final recent in widget.state.recentSearches)
                        ActionChip(
                          avatar: const Icon(Icons.history_rounded, size: 17),
                          label: Text(recent),
                          onPressed: () {
                            _controller.text = recent;
                            _setQuery(recent);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  const SectionHeader(title: 'کټګورۍ'),
                  GridView.count(
                    crossAxisCount: wide ? 5 : 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.25,
                    children: [
                      for (var i = 0; i < tvCategories.length - 1; i++)
                        _categoryTile(context, tvCategories[i + 1], i),
                    ],
                  ),
                ] else if (channelResults.isEmpty && stationResults.isEmpty)
                  EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'څه ونه موندل شول',
                    message: 'د «$q» لپاره هېڅ چینل یا راډیو ونه موندل شوه.',
                  )
                else ...[
                  if (channelResults.isNotEmpty) ...[
                    const SectionHeader(title: 'چینلونه'),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < channelResults.length; i++) ...[
                              _channelRow(context, channelResults[i]),
                              if (i != channelResults.length - 1)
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
                    const SizedBox(height: 22),
                  ],
                  if (stationResults.isNotEmpty) ...[
                    const SectionHeader(title: 'راډیوګانې'),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < stationResults.length; i++) ...[
                              StationRow(
                                station: stationResults[i],
                                state: widget.state,
                                onTap: () => widget.onOpenPlayer(
                                  MediaKind.radio,
                                  stationResults[i].id,
                                ),
                              ),
                              if (i != stationResults.length - 1)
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
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _categoryTile(BuildContext context, String category, int index) {
    final dark = isDark(context);
    final icons = <String, IconData>{
      'خبرونه': Icons.newspaper_rounded,
      'سپورت': Icons.sports_soccer_rounded,
      'تفریح': Icons.movie_rounded,
      'ماشومان': Icons.child_care_rounded,
      'دیني': Icons.mosque_rounded,
    };
    return Card(
      color: AppColors.pastel(index, dark),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          _controller.text = category;
          _setQuery(category);
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icons[category] ?? Icons.category_rounded,
                color: AppColors.pastelInk(index, dark),
              ),
              const Spacer(),
              Text(
                category,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.pastelInk(index, dark),
                  fontFamily: 'Vazirmatn',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _channelRow(BuildContext context, Channel channel) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => widget.onOpenPlayer(MediaKind.tv, channel.id),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            LetterTile(letter: channel.letter, colorIndex: channel.colorIndex),
            const SizedBox(width: 12),
            Expanded(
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
                ],
              ),
            ),
            const LiveBadge(),
            FavoriteButton(state: widget.state, id: channel.id),
          ],
        ),
      ),
    );
  }
}
