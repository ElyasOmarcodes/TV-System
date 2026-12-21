import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/ui.dart';
import 'home_screen.dart';

/// Lists TV channels (grid) or radio stations (list), filterable by
/// region (inside / abroad) and category.
class BrowseScreen extends StatefulWidget {
  const BrowseScreen({
    super.key,
    required this.state,
    required this.title,
    required this.items,
    required this.onOpen,
  });

  final AppState state;
  final String title;
  final List<Channel> Function() items;
  final OpenChannel onOpen;

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  Region? _region;
  Category? _category;

  bool _youtube = true;
  bool _onlineOnly = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final items = widget.items();
    final state = widget.state;
    final cats = {for (final c in items) c.category}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final shown = items
        .where((c) =>
            (_region == null || c.region == _region) &&
            (_category == null || c.category == _category) &&
            (_youtube || c.hasDirect) &&
            (!_onlineOnly || state.healthOf(c) != StreamHealth.offline))
        .toList();
    final t = Theme.of(context).textTheme;
    final isTv = items.isNotEmpty && items.first.isTv;
    final hasYt = items.any((c) => c.youtubeOnly);

    return LayoutBuilder(
        builder: (context, box) {
          final pad = box.maxWidth < 600 ? 14.0 : 24.0;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 20, pad, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: t.headlineSmall),
                      Text(
                        '${shown.length} له ${items.length} — ژوندۍ خپرونې',
                        style: t.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      FilterBar(
                        region: _region,
                        onRegion: (r) => setState(() => _region = r),
                        categories: cats,
                        category: _category,
                        onCategory: (c) => setState(() => _category = c),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (hasYt)
                            FilterChip(
                              label: const Text('د YouTube چینلونه'),
                              selected: _youtube,
                              onSelected: (v) => setState(() => _youtube = v),
                            ),
                          FilterChip(
                            label: const Text('یوازې ژوندي'),
                            selected: _onlineOnly,
                            onSelected: (v) {
                              setState(() => _onlineOnly = v);
                              if (v && state.health.isEmpty) {
                                state.checkStreams();
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (shown.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.filter_alt_off_rounded,
                    title: 'په دې ټاکنه کې هېڅ نشته',
                    message: 'بله ډله یا سیمه وټاکئ',
                  ),
                )
              else if (isTv)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, 4, pad, 110),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 230,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.95,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (_, i) => ChannelCard(
                      state: widget.state,
                      channel: shown[i],
                      onOpen: () => widget.onOpen(shown[i]),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, 4, pad, 110),
                  sliver: SliverToBoxAdapter(
                    child: Panel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < shown.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            ChannelRow(
                              state: widget.state,
                              channel: shown[i],
                              onOpen: () => widget.onOpen(shown[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
    );
  }
}
