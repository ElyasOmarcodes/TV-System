import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/scope.dart';
import '../captions/hub.dart';
import '../captions/session.dart';
import 'channels_page.dart';
import 'glass.dart';
import 'listenable.dart';
import 'live_text.dart';
import 'player_pane.dart';
import 'theme.dart';
import 'widgets.dart';

/// Live text of several channels at once. One of them can be heard; the
/// others are only read. Each pane repaints on its own.
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  /// One channel fills the page.
  String? _big;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(app.hub),
      builder: (context, _) {
        final sessions = app.hub.sessions;
        final big = sessions.where((s) => s.target.id == _big).firstOrNull;
        final n = sessions.length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PageTitle(
              'لایو',
              subtitle: n == 0 ? 'د څو چینلونو خبرې په یو وخت ولولئ' : '$n له ${CaptionHub.maxSessions} څخه روان دي',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (big != null)
                  IconButton(
                    tooltip: 'ټول یو ځای ښکاره کړئ',
                    onPressed: () => setState(() => _big = null),
                    icon: const Icon(Icons.grid_view_rounded),
                  ),
                if (n > 1)
                  IconButton(
                    tooltip: 'ټول بند کړئ',
                    onPressed: () => app.hub.stopAll(),
                    icon: const Icon(Icons.stop_circle_outlined),
                  ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: n >= CaptionHub.maxSessions ? null : () => addChannels(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('چینل'),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: sessions.isEmpty
                  ? const _Empty()
                  : big != null
                      ? Padding(
                          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 12),
                          child: _Pane(big, onBig: () => setState(() => _big = null), big: true))
                      : _Grid(sessions, onBig: (id) => setState(() => _big = id)),
            ),
          ]),
        );
      },
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.sessions, {required this.onBig});

  final List<CaptionSession> sessions;
  final ValueChanged<String> onBig;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom + 12;
    return LayoutBuilder(builder: (context, box) {
      final n = sessions.length;
      final h = box.maxHeight - inset;
      // As many columns as text can use; rows fill the height until they
      // would be too low to read.
      final cols = (box.maxWidth / 380).floor().clamp(1, n <= 4 ? 2 : 4).clamp(1, n);
      final rows = (n / cols).ceil();
      final height = ((h - 12 * (rows - 1)) / rows).clamp(cols == 1 ? 260.0 : 240.0, h.clamp(260.0, 4000.0));
      return GridView.builder(
        padding: EdgeInsets.only(bottom: inset),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisExtent: height,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: n,
        itemBuilder: (context, i) {
          final s = sessions[i];
          return _Pane(s, key: ValueKey(s), compact: n > 2, onBig: n > 1 ? () => onBig(s.target.id) : null);
        },
      );
    });
  }
}

/// Picks channels and starts their text: several can be chosen at once.
Future<void> addChannels(BuildContext context) async {
  final app = AppScope.of(context);
  if (!app.settings.hasKey) {
    toast(context, 'لومړی په تنظیماتو کې د Gemini API کیلي ورکړئ.');
    app.tab.value = Tabs.settings;
    return;
  }
  Widget list(BuildContext sheet) => Column(children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 10, 0),
          child: Row(children: [
            Expanded(child: Text('کوم چینلونه ولیکل شي؟', style: Theme.of(sheet).textTheme.titleMedium)),
            ListenableBuilder(
              listenable: ObservableListenable(app.hub),
              builder: (_, _) => Tag('${app.hub.sessions.length} / ${CaptionHub.maxSessions}', latin: true),
            ),
            TextButton(onPressed: () => Navigator.of(sheet).pop(), child: const Text('بشپړ شو')),
          ]),
        ),
        Expanded(
          child: ChannelBrowser(
            picking: true,
            onOpen: (c) {
              final err = app.toggleCaptions(c);
              if (err != null) toast(context, err);
            },
          ),
        ),
      ]);
  if (MediaQuery.sizeOf(context).width >= 760) {
    await showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 480, height: MediaQuery.sizeOf(d).height * 0.8, child: list(d)),
      ),
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SizedBox(height: MediaQuery.sizeOf(sheet).height * 0.86, child: list(sheet)),
    );
  }
}

class _Pane extends StatelessWidget {
  const _Pane(this.session, {super.key, this.compact = false, this.big = false, this.onBig});

  final CaptionSession session;
  final bool compact;
  final bool big;
  final VoidCallback? onBig;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final channel = app.catalog.byId(session.target.id);
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: ValueListenableBuilder<Channel?>(
        valueListenable: app.player.current,
        builder: (context, playing, text) {
          final heard = playing?.id == session.target.id;
          return Panel(
            clip: true,
            child: Column(children: [
              ColoredBox(
                color: heard ? Palette.of(context).accentSoft : Colors.transparent,
                child: LiveTextHeader(
                  session,
                  title: session.target.name,
                  leading: channel == null
                      ? null
                      : Pressable(
                          label: 'پرانیزئ',
                          onTap: () {
                            app.open(channel);
                            if (MediaQuery.sizeOf(context).width < 760) {
                              PlayerPage.open(context);
                            } else {
                              app.tab.value = Tabs.home;
                            }
                          },
                          child: ChannelAvatar(channel, size: 38)),
                  actions: [
                    if (channel != null)
                      IconButton(
                        tooltip: heard ? 'غږ یې بند کړئ' : 'غږ یې واورئ',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(heard ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            size: 21, color: heard ? scheme.primary : null),
                        onPressed: () {
                          app.pin(channel.id);
                          heard ? app.player.stop() : app.open(channel);
                        },
                      ),
                    if (onBig != null)
                      IconButton(
                        tooltip: big ? 'کوچنی' : 'لوی',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(big ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded, size: 18),
                        onPressed: onBig,
                      ),
                    IconButton(
                      tooltip: 'لیکل یې بند کړئ',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 21),
                      onPressed: () => app.hub.stop(session.target.id),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Palette.of(context).border),
              Expanded(child: text!),
            ]),
          );
        },
        child: LiveText(session, compact: compact),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  static const suggestions = ['radio-rta', 'radio-shariat', 'radio-bbc-pashto', 'radio-azadi-pashto', 'tv-tolonews'];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return EmptyState(
      icon: Icons.subtitles_rounded,
      title: 'څو چینلونه، یو نظر',
      text: 'تر ${CaptionHub.maxSessions} چینلونو خبرې په یو وخت لیکل کېږي. یو یې اورئ، نور یې لولئ؛ '
          'اصول مو هم په ټولو کې کار کوي.',
      actions: [
        for (final id in suggestions)
          if (app.catalog.byId(id) case final c?)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text(c.name),
              onPressed: () => startText(context, c),
            ),
      ],
    );
  }
}
