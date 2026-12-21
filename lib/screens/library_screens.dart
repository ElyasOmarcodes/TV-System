import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/channels.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/ui.dart';
import 'home_screen.dart';

EdgeInsets _pagePadding(BoxConstraints box) {
  final p = box.maxWidth < 600 ? 14.0 : 24.0;
  return EdgeInsets.fromLTRB(p, 20, p, 110);
}

Widget _list(AppState state, List<Channel> items, OpenChannel onOpen) {
  return Panel(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          ChannelRow(
            state: state,
            channel: items[i],
            onOpen: () => onOpen(items[i]),
          ),
        ],
      ],
    ),
  );
}

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key, required this.state, required this.onOpen});

  final AppState state;
  final OpenChannel onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final favs = state.favorites;
          final recent = state.recentChannels;
          return ListView(
            padding: _pagePadding(box),
            children: [
              Text('خوښې', style: t.headlineSmall),
              Text('ستاسو غوره چینلونه او وروستي کتل شوي', style: t.bodySmall),
              const SizedBox(height: 16),
              if (favs.isEmpty)
                const EmptyState(
                  icon: Icons.favorite_border_rounded,
                  title: 'تر اوسه مو هېڅ نه دي خوښ کړي',
                  message: 'د هر چینل تر څنګ زړه ووهئ',
                )
              else
                _list(state, favs, onOpen),
              if (recent.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text('وروستي', style: t.titleLarge),
                const SizedBox(height: 10),
                _list(state, recent, onOpen),
              ],
            ],
          );
        },
      ),
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.state, required this.onOpen});

  final AppState state;
  final OpenChannel onOpen;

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

  void _set(String q) {
    _controller.text = q;
    setState(() => _query = q);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final state = widget.state;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final results = _query.trim().isEmpty
              ? <Channel>[]
              : allChannels.where((c) => c.matches(_query)).toList();
          return ListView(
            padding: _pagePadding(box),
            children: [
              Text('لټون', style: t.headlineSmall),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _query = v),
                onSubmitted: state.addRecentSearch,
                decoration: InputDecoration(
                  hintText: 'د چینل یا راډیو نوم، ډله یا FM…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'پاک کړئ',
                          onPressed: () => _set(''),
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              if (_query.trim().isEmpty) ...[
                if (state.recentSearches.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text('وروستي لټونونه', style: t.titleMedium),
                      ),
                      TextButton(
                        onPressed: state.clearSearches,
                        child: const Text('پاک کړئ'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final q in state.recentSearches)
                        ActionChip(label: Text(q), onPressed: () => _set(q)),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
                Text('وړاندیزونه', style: t.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final q in ['خبرونه', 'BBC', 'موسیقي', 'FM', 'دیني', 'RTA'])
                      ActionChip(label: Text(q), onPressed: () => _set(q)),
                  ],
                ),
              ] else if (results.isEmpty)
                const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'هېڅ ونه موندل شو',
                  message: 'بل نوم وازمویئ، په پښتو یا انګلیسي',
                )
              else ...[
                Text('${results.length} پایلې', style: t.bodySmall),
                const SizedBox(height: 8),
                _list(state, results, (c) {
                  state.addRecentSearch(_query);
                  widget.onOpen(c);
                }),
              ],
            ],
          );
        },
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

  static const _accents = [
    Color(0xFFA70D67),
    Color(0xFF0B6E63),
    Color(0xFF2C4A8A),
    Color(0xFF94502A),
    Color(0xFF57418F),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) => ListView(
          padding: _pagePadding(box),
          children: [
            Text('تنظیمات', style: t.headlineSmall),
            const SizedBox(height: 16),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تیاره بڼه'),
                    value: state.darkMode,
                    onChanged: state.setDarkMode,
                  ),
                  const Divider(),
                  const SizedBox(height: 8),
                  Text('اصلي رنګ', style: t.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    children: [
                      for (final c in _accents)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => state.setAccent(c),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: state.accent.toARGB32() == c.toARGB32()
                                  ? Border.all(
                                      color: t.bodyMedium!.color!,
                                      width: 3,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Panel(
              color: AppColors.pastel(1, isDark(context)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('د چینلونو سرچینې', style: t.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'د تلویزیونونو لینکونه د iptv-org له عامه لېست او د '
                    'راډیوګانو لینکونه د radio-browser.info له لارښود څخه '
                    'اخیستل شوي دي. دا لینکونه د خپرونکو دي او کېدای شي '
                    'بدل شي یا ودرېږي. هغه چینلونه چې نښه یې لري، په وروستۍ '
                    'ازموینه کې ونه موندل شول.',
                    style: t.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('د پروګرام په اړه', style: t.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'ټي وي سیستم 0.2 — د افغاني تلویزیونونو او راډیوګانو ژوندۍ '
                    'کتنه او اورېدنه. راتلونکی پړاو: د خبرو ژوندی لیکل '
                    '(live captions) په پښتو او دري.',
                    style: t.bodyMedium,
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
