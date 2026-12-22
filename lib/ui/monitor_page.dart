import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/scope.dart';
import '../captions/hub.dart';
import '../captions/session.dart';
import 'caption_view.dart';
import 'channels_page.dart';
import 'listenable.dart';
import 'widgets.dart';

/// Live captions of up to four channels at once. One of them can be heard;
/// the others are read only.
class MonitorPage extends StatelessWidget {
  const MonitorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(app.hub),
      builder: (context, _) {
        final sessions = app.hub.sessions;
        return Column(children: [
          _Bar(count: sessions.length),
          Expanded(
            child: sessions.isEmpty
                ? const _Empty()
                : LayoutBuilder(builder: (context, box) {
                    final cols = box.maxWidth >= 1100 ? 2 : 1;
                    if (cols == 1) {
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        children: [
                          for (final s in sessions)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: SizedBox(
                                height: sessions.length == 1 ? box.maxHeight - 24 : 320,
                                child: _Pane(s),
                              ),
                            ),
                        ],
                      );
                    }
                    final rows = (sessions.length / 2).ceil();
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Column(children: [
                        for (var r = 0; r < rows; r++)
                          Expanded(
                            child: Row(children: [
                              for (var c = 0; c < 2; c++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: r * 2 + c < sessions.length
                                        ? _Pane(sessions[r * 2 + c])
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                            ]),
                          ),
                      ]),
                    );
                  }),
          ),
        ]);
      },
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ژوندی متن', style: t.titleLarge),
            Text('$count له ${CaptionHub.maxSessions} چینلونو · یو یې اورېدل کېږي، نور یې لوستل کېږي',
                style: t.bodySmall),
          ]),
        ),
        FilledButton.icon(
          onPressed: count >= CaptionHub.maxSessions ? null : () => addChannel(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('چینل'),
        ),
      ]),
    );
  }
}

/// Picks a channel and starts its captions.
Future<void> addChannel(BuildContext context) async {
  final app = AppScope.of(context);
  final c = await showModalBottomSheet<Channel>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SizedBox(
      height: MediaQuery.sizeOf(sheet).height * 0.8,
      child: ChannelList(openPlayer: false, onPick: (c) => Navigator.of(sheet).pop(c)),
    ),
  );
  if (c == null || !context.mounted) return;
  final err = app.toggleCaptions(c);
  if (err != null) {
    toast(context, err);
    if (!app.settings.hasKey) app.tab.value = 2;
  }
}

class _Pane extends StatelessWidget {
  const _Pane(this.session);

  final CaptionSession session;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        ValueListenableBuilder<Channel?>(
          valueListenable: app.player.current,
          builder: (context, playing, _) => CaptionHeader(
            session,
            listening: playing?.id == session.target.id,
            onListen: () {
              final c = app.catalog.byId(session.target.id);
              if (c == null) return;
              if (playing?.id == c.id) {
                app.player.stop();
              } else {
                app.player.play(c);
              }
            },
            onClose: () => app.hub.stop(session.target.id),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: CaptionView(session, compact: true)),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  static const suggestions = ['radio-rta', 'radio-bbc-pashto', 'radio-azadi-pashto', 'radio-afintl'];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(children: [
            Icon(Icons.subtitles_rounded, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('څو چینلونه په یو وخت', style: t.titleMedium),
            const SizedBox(height: 6),
            Text(
              'تر څلورو تلویزیونونو یا راډیوګانو خبرې په یو وخت متن کېږي. '
              'هر چینل خپله برخه لري؛ د 🔊 په تڼۍ یې غږ اورئ.',
              textAlign: TextAlign.center,
              style: t.bodySmall,
            ),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final id in suggestions)
                if (app.catalog.byId(id) case final c?)
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: Text(c.name),
                    onPressed: () {
                      final err = app.toggleCaptions(c);
                      if (err != null) {
                        toast(context, err);
                        if (!app.settings.hasKey) app.tab.value = 2;
                      }
                    },
                  ),
            ]),
          ]),
        ),
      ),
    );
  }
}
