import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import '../widgets/common.dart';

class RadioScreen extends StatelessWidget {
  const RadioScreen({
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
                Text('راډیو', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  '${stations.length} راډیوګانې — خپله خوښه وټاکئ او واورئ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 18),
                if (wide)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: stations.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          mainAxisExtent: 92,
                        ),
                    itemBuilder: (context, i) => Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: StationRow(
                          station: stations[i],
                          state: state,
                          onTap: () =>
                              onOpenPlayer(MediaKind.radio, stations[i].id),
                        ),
                      ),
                    ),
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < stations.length; i++) ...[
                            StationRow(
                              station: stations[i],
                              state: state,
                              onTap: () =>
                                  onOpenPlayer(MediaKind.radio, stations[i].id),
                            ),
                            if (i != stations.length - 1)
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
          },
        );
      },
    );
  }
}
