import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../widgets/common.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({
    super.key,
    required this.state,
    required this.onOpenPlayer,
  });

  final AppState state;
  final OpenPlayer onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final favChannels = channels
            .where((c) => state.isFavorite(c.id))
            .toList();
        final favStations = stations
            .where((s) => state.isFavorite(s.id))
            .toList();

        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            if (favChannels.isEmpty && favStations.isEmpty) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 110),
                children: [
                  Text(
                    'خوښې',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 40),
                  const EmptyState(
                    icon: Icons.favorite_border_rounded,
                    title: 'تر اوسه خوښې نشته',
                    message: 'د هر چینل یا راډیو تر څنګ زړه کېکاږئ، دلته به راښکاره شي.',
                  ),
                ],
              );
            }
            final columns = (constraints.maxWidth / 210).floor().clamp(2, 5);
            return ListView(
              padding: EdgeInsets.fromLTRB(
                wide ? 28 : 18,
                22,
                wide ? 28 : 18,
                110,
              ),
              children: [
                Text('خوښې', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  '${state.favoritesCount} خوښې مو ساتلې دي',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (favChannels.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  const SectionHeader(title: 'خوښ چینلونه'),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: favChannels.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.86,
                    ),
                    itemBuilder: (context, i) => ChannelCard(
                      channel: favChannels[i],
                      state: state,
                      onTap: () =>
                          onOpenPlayer(MediaKind.tv, favChannels[i].id),
                    ),
                  ),
                ],
                if (favStations.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  const SectionHeader(title: 'خوښې راډیوګانې'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < favStations.length; i++) ...[
                            StationRow(
                              station: favStations[i],
                              state: state,
                              onTap: () => onOpenPlayer(
                                MediaKind.radio,
                                favStations[i].id,
                              ),
                            ),
                            if (i != favStations.length - 1)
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
            );
          },
        );
      },
    );
  }
}
