import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/scope.dart';
import '../captions/hub.dart';
import '../captions/session.dart';
import 'caption_view.dart';
import 'channels_page.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

/// Live text of up to four channels at once. One of them can be heard;
/// the others are only read. Each pane repaints on its own, so four
/// channels writing at once do not slow the window down.
class MonitorPage extends StatelessWidget {
  const MonitorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(app.hub),
      builder: (context, _) {
        final sessions = app.hub.sessions;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageTitle(
              'ژوندی متن',
              subtitle: sessions.isEmpty
                  ? 'تر ${CaptionHub.maxSessions} چینلونو په یو وخت'
                  : '${sessions.length} له ${CaptionHub.maxSessions} · یو یې اورېدل کېږي، نور یې لوستل کېږي',
              trailing: FilledButton.icon(
                onPressed: sessions.length >= CaptionHub.maxSessions ? null : () => addChannel(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('چینل'),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.medium,
                child: sessions.isEmpty
                    ? const _Empty(key: ValueKey('empty'))
                    : _Grid(sessions, key: const ValueKey('grid')),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.sessions, {super.key});

  final List<CaptionSession> sessions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final n = sessions.length;
      final wide = box.maxWidth >= 900;
      final compact = n > 2;
      if (!wide) {
        // Phones: one under the other; a single channel fills the page.
        return ListView(
          children: [
            for (final s in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SizedBox(
                  height: n == 1 ? box.maxHeight : 360,
                  child: _Pane(s, key: ValueKey(s), compact: compact),
                ),
              ),
            if (n > 1 && n < CaptionHub.maxSessions) const SizedBox(height: 120, child: _AddTile()),
          ],
        );
      }
      // Desktop: 1 → whole, 2 → side by side, 3–4 → 2×2 (with an "add"
      // tile in a free cell).
      final cells = <Widget>[
        for (final s in sessions) _Pane(s, key: ValueKey(s), compact: compact),
        if (n >= 2 && n < CaptionHub.maxSessions) const _AddTile(),
      ];
      if (n == 1) {
        return Row(children: [
          Expanded(flex: 3, child: cells[0]),
          const SizedBox(width: 12),
          const SizedBox(width: 220, child: _AddTile(tall: true)),
        ]);
      }
      if (cells.length <= 2) {
        return Row(children: [
          Expanded(child: cells[0]),
          const SizedBox(width: 12),
          Expanded(child: cells[1]),
        ]);
      }
      return Column(children: [
        Expanded(
          child: Row(children: [
            Expanded(child: cells[0]),
            const SizedBox(width: 12),
            Expanded(child: cells[1]),
          ]),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(children: [
            Expanded(child: cells[2]),
            const SizedBox(width: 12),
            Expanded(child: cells.length > 3 ? cells[3] : const SizedBox.shrink()),
          ]),
        ),
      ]);
    });
  }
}

/// Picks a channel and starts its captions.
Future<void> addChannel(BuildContext context) async {
  final app = AppScope.of(context);
  final wide = MediaQuery.sizeOf(context).width >= 760;
  Widget list(BuildContext sheet) => ChannelList(openPlayer: false, onPick: (c) => Navigator.of(sheet).pop(c));
  final c = wide
      ? await showDialog<Channel>(
          context: context,
          builder: (d) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: 460, height: MediaQuery.sizeOf(d).height * 0.78, child: list(d)),
          ),
        )
      : await showModalBottomSheet<Channel>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (sheet) => SizedBox(height: MediaQuery.sizeOf(sheet).height * 0.8, child: list(sheet)),
        );
  if (c == null || !context.mounted) return;
  final err = app.toggleCaptions(c);
  if (err != null) {
    toast(context, err);
    if (!app.settings.hasKey) app.tab.value = 2;
  }
}

class _Pane extends StatelessWidget {
  const _Pane(this.session, {super.key, required this.compact});

  final CaptionSession session;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final channel = app.catalog.byId(session.target.id);
    return FadeSlideIn(
      child: RepaintBoundary(
        child: Panel(
          clip: true,
          child: Column(children: [
            ValueListenableBuilder<Channel?>(
              valueListenable: app.player.current,
              builder: (context, playing, _) {
                final heard = playing?.id == session.target.id;
                return AnimatedContainer(
                  duration: Motion.medium,
                  color: heard ? Palette.of(context).accentSoft : Colors.transparent,
                  child: CaptionHeader(
                    session,
                    leading: channel == null ? null : ChannelAvatar(channel, size: 36),
                    listening: heard,
                    onListen: channel == null
                        ? null
                        : () => heard ? app.player.stop() : app.player.play(channel),
                    onClose: () => app.hub.stop(session.target.id),
                  ),
                );
              },
            ),
            Divider(height: 1, color: Palette.of(context).border),
            Expanded(child: CaptionView(session, compact: compact)),
          ]),
        ),
      ),
    );
  }
}

/// A dashed free cell that adds a channel.
class _AddTile extends StatelessWidget {
  const _AddTile({this.tall = false});

  final bool tall;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Palette.of(context).sunken,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => addChannel(context),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: scheme.surface, shape: BoxShape.circle),
              child: Icon(Icons.add_rounded, color: scheme.primary),
            ),
            const SizedBox(height: 8),
            Text('بل چینل', style: Theme.of(context).textTheme.titleSmall),
            if (tall)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text('تر ${CaptionHub.maxSessions} چینلونو یو ځای',
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({super.key});

  static const suggestions = ['radio-rta', 'radio-shariat', 'radio-bbc-pashto', 'radio-azadi-pashto'];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return EmptyState(
      icon: Icons.dashboard_rounded,
      title: 'څو چینلونه په یو وخت',
      text: 'تر څلورو تلویزیونونو یا راډیوګانو خبرې په یو وخت متن کېږي. هر چینل خپله برخه لري؛ '
          'د 🔊 تڼۍ یې غږ اورئ، نور یوازې لوستل کېږي.',
      actions: [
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
      ],
    );
  }
}
