import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models.dart';
import 'common.dart';

/// Persistent mini-player shown while something is "playing" (mock).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.state, required this.onOpen});

  final AppState state;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final id = state.playingId;
    final kind = state.playingKind;
    if (id == null || kind == null) return const SizedBox.shrink();

    final isTv = kind == MediaKind.tv;
    final name = isTv ? channelById(id).name : stationById(id).name;
    final program = isTv ? channelById(id).program : stationById(id).program;
    final letter = isTv ? channelById(id).letter : stationById(id).letter;
    final colorIndex = isTv
        ? channelById(id).colorIndex
        : stationById(id).colorIndex;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                LetterTile(letter: letter, colorIndex: colorIndex, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        program,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Waveform(
                  playing: state.isPlaying,
                  color: state.accent,
                  bars: 7,
                  height: 20,
                ),
                const SizedBox(width: 10),
                PlayCircleButton(
                  playing: state.isPlaying,
                  size: 42,
                  onPressed: state.togglePlayPause,
                ),
                IconButton(
                  tooltip: 'بند کړئ',
                  onPressed: state.stop,
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
