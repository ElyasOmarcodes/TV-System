import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/ui.dart';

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
        builder: (context, box) {
          final p = box.maxWidth < 600 ? 14.0 : 24.0;
          final online =
              state.health.values.where((h) => h == StreamHealth.online).length;
          final offline = state.health.values
              .where((h) => h == StreamHealth.offline)
              .length;
          return ListView(
            padding: EdgeInsets.fromLTRB(p, 20, p, 110),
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
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('YouTube ته لومړیتوب'),
                      subtitle: const Text(
                        'کوم چینل چې دواړه لري، لومړی د YouTube له لارې پرانیستل شي',
                      ),
                      value: state.preferYoutube,
                      onChanged: state.setPreferYoutube,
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
                                border:
                                    state.accent.toARGB32() == c.toARGB32()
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PanelTitle(
                      'د سټریمونو ازموینه',
                      subtitle: 'معلومه کړئ چې کوم مستقیم سټریمونه اوس ژوندي دي',
                      trailing: FilledButton.icon(
                        onPressed: state.checking ? null : state.checkStreams,
                        icon: const Icon(Icons.network_check_rounded),
                        label: Text(
                          state.checking
                              ? '${state.checked}/${state.directCount}'
                              : 'ازموینه',
                        ),
                      ),
                    ),
                    if (state.checking)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(
                          value: state.directCount == 0
                              ? null
                              : state.checked / state.directCount,
                        ),
                      )
                    else if (online + offline > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Wrap(
                          spacing: 16,
                          children: [
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              const HealthDot(health: StreamHealth.online),
                              const SizedBox(width: 6),
                              Text('$online ژوندي'),
                            ]),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              const HealthDot(health: StreamHealth.offline),
                              const SizedBox(width: 6),
                              Text('$offline نه چلېږي'),
                            ]),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const PanelTitle(
                      'خپل چینلونه',
                      subtitle:
                          'هر تلویزیون یا راډیو چې لینک یې لرئ (m3u8، mp3) ورزیات کړئ',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => showAddChannelDialog(context, state),
                          icon: const Icon(Icons.add_link_rounded),
                          label: const Text('چینل ورزیات کړئ'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => showImportDialog(context, state),
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: const Text('M3U لېست راوړئ'),
                        ),
                      ],
                    ),
                    for (final c in state.customChannels)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ChannelLogo(c, size: 40),
                        title: Text(c.name),
                        subtitle: Text(
                          c.streamUrl ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: 'لرې یې کړئ',
                          onPressed: () => state.removeCustom(c),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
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
                      'مستقیم سټریمونه له iptv-org، radio-browser.info، TuneIn او '
                      'د خپرونکو له خپلو ویبپاڼو (BBC، ازادي، مشال) اخیستل شوي. '
                      'طلوع، لمر، شمشاد، یک، آریانا، خورشید، زن او نور عامه سټریم '
                      'نه لري؛ دوی د خپل رسمي YouTube چینل له لارې ژوندي ښودل کېږي. '
                      'لینکونه د خپرونکو دي او کېدای شي بدل شي.',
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
                      'ټي وي سیستم 0.3 — ${state.tv.length} تلویزیونونه او '
                      '${state.radio.length} راډیوګانې. راتلونکی پړاو: ژوندي '
                      'لیکلي کپشنونه (live captions) په پښتو او دري.',
                      style: t.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<void> showAddChannelDialog(BuildContext context, AppState state) {
  final name = TextEditingController();
  final url = TextEditingController();
  var kind = MediaKind.tv;
  var region = Region.inside;
  String? error;
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('نوی چینل'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(hintText: 'نوم'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: url,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'https://…/stream.m3u8',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<MediaKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: MediaKind.tv, label: Text('تلویزیون')),
                  ButtonSegment(value: MediaKind.radio, label: Text('راډیو')),
                ],
                selected: {kind},
                onSelectionChanged: (s) => setD(() => kind = s.first),
              ),
              const SizedBox(height: 8),
              SegmentedButton<Region>(
                showSelectedIcon: false,
                segments: [
                  for (final r in Region.values)
                    ButtonSegment(value: r, label: Text(r.label)),
                ],
                selected: {region},
                onSelectionChanged: (s) => setD(() => region = s.first),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('لغوه'),
          ),
          FilledButton(
            onPressed: () {
              final u = url.text.trim();
              final uri = Uri.tryParse(u);
              if (uri == null || !uri.isScheme('https') && !uri.isScheme('http')) {
                setD(() => error = 'سم لینک ولیکئ (https://…)');
                return;
              }
              final n = name.text.trim().isEmpty ? uri.host : name.text.trim();
              state.addCustom(Channel(
                id: state.newCustomId(),
                kind: kind,
                name: n,
                latinName: n,
                region: region,
                category: Category.general,
                languages: const [],
                streamUrl: u,
                colorIndex: state.customChannels.length % 6,
                custom: true,
              ));
              Navigator.pop(ctx);
            },
            child: const Text('ورزیات یې کړئ'),
          ),
        ],
      ),
    ),
  );
}

Future<void> showImportDialog(BuildContext context, AppState state) {
  final text = TextEditingController();
  var kind = MediaKind.tv;
  var busy = false;
  String? message;
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('M3U لېست'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: text,
                minLines: 3,
                maxLines: 8,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  hintText: 'د M3U لینک (https://…/list.m3u) یا د لېست متن دلته کېږدئ',
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<MediaKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: MediaKind.tv, label: Text('تلویزیون')),
                  ButtonSegment(value: MediaKind.radio, label: Text('راډیو')),
                ],
                selected: {kind},
                onSelectionChanged: (s) => setD(() => kind = s.first),
              ),
              if (message != null) ...[
                const SizedBox(height: 10),
                Text(message!),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('بند'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    var body = text.text.trim();
                    setD(() => busy = true);
                    if (body.startsWith('http') && !body.contains('\n')) {
                      try {
                        final r = await http
                            .get(Uri.parse(body))
                            .timeout(const Duration(seconds: 20));
                        body = r.body;
                      } catch (_) {
                        setD(() {
                          busy = false;
                          message = 'لېست رانه وړل شو. متن یې دلته کاپي کړئ.';
                        });
                        return;
                      }
                    }
                    final n = state.importM3u(body, kind);
                    setD(() {
                      busy = false;
                      message = n == 0
                          ? 'نوی چینل ونه موندل شو'
                          : '$n چینلونه ورزیات شول';
                    });
                  },
            child: Text(busy ? '…' : 'راوړئ'),
          ),
        ],
      ),
    ),
  );
}
