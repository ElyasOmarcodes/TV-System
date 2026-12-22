import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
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
              : state.all.where((c) => c.matches(_query)).toList();
          // A typed FM frequency ("105.2") also finds the stations
          // registered on it, in every province.
          final mhz = _query.trim().isEmpty ? null : parseFm(_query);
          final onAir = mhz == null ? <Frequency>[] : state.fmAt(mhz);
          for (final f in onAir) {
            final c = state.channelOf(f);
            if (c != null && !results.contains(c)) results.insert(0, c);
          }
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
              ] else if (results.isEmpty && onAir.isEmpty)
                const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'هېڅ ونه موندل شو',
                  message: 'بل نوم وازمویئ، په پښتو یا انګلیسي',
                )
              else ...[
                if (onAir.isNotEmpty) ...[
                  Text(
                    'په ${mhz!.toStringAsFixed(1)} FM: ${onAir.map((f) => f.name).toSet().join('، ')}',
                    style: t.titleSmall,
                  ),
                  const SizedBox(height: 6),
                ],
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

