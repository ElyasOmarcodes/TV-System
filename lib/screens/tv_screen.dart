import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../widgets/common.dart';

class TvScreen extends StatefulWidget {
  const TvScreen({super.key, required this.state, required this.onOpenPlayer});

  final AppState state;
  final OpenPlayer onOpenPlayer;

  @override
  State<TvScreen> createState() => _TvScreenState();
}

class _TvScreenState extends State<TvScreen> {
  String _category = 'ټول';

  @override
  Widget build(BuildContext context) {
    final filtered = _category == 'ټول'
        ? channels
        : channels.where((c) => c.category == _category).toList();

    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final columns = (constraints.maxWidth / 210).floor().clamp(2, 5);
            return ListView(
              padding: EdgeInsets.fromLTRB(
                wide ? 28 : 18,
                22,
                wide ? 28 : 18,
                110,
              ),
              children: [
                Text(
                  'تلویزون',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  '${channels.length} چینلونه — ټول اوس ژوندي خپرېږي',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 18),
                CategoryChips(
                  categories: tvCategories,
                  selected: _category,
                  onSelected: (cat) => setState(() => _category = cat),
                ),
                const SizedBox(height: 18),
                if (filtered.isEmpty)
                  const EmptyState(
                    icon: Icons.live_tv_rounded,
                    title: 'چینل ونه موندل شو',
                    message: 'په دې کټګورۍ کې تر اوسه چینل نشته.',
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: filtered.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.86,
                    ),
                    itemBuilder: (context, i) {
                      final channel = filtered[i];
                      return ChannelCard(
                        channel: channel,
                        state: widget.state,
                        onTap: () =>
                            widget.onOpenPlayer(MediaKind.tv, channel.id),
                      );
                    },
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
