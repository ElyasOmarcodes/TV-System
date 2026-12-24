import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/scope.dart';
import '../rules/alert.dart';
import '../rules/rule.dart';
import 'glass.dart';
import 'icons.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

Color severityColor(Severity s) => switch (s) {
      Severity.info => AppColors.turquoise,
      Severity.warning => AppColors.saffron,
      Severity.urgent => AppColors.live,
    };

/// Everything the rules found, newest first: what was said, the matching
/// words marked, and its recording.
class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  String _query = '';
  Severity? _severity;
  String? _rule;
  String? _channel;
  bool _kept = false;

  bool get _filtered => _query.isNotEmpty || _severity != null || _rule != null || _channel != null || _kept;

  List<Alert> _shown(List<Alert> all) => [
        for (final a in all)
          if ((_severity == null || a.severity == _severity) &&
              (_rule == null || a.ruleId == _rule) &&
              (_channel == null || a.channelId == _channel) &&
              (!_kept || a.kept) &&
              (_query.isEmpty || a.text.contains(_query) || a.ruleName.contains(_query) || a.channelName.contains(_query)))
            a,
      ];

  Future<void> _menu(String v) async {
    final store = AppScope.of(context).alerts;
    switch (v) {
      case 'seen':
        store.markAllSeen();
      case 'copy':
        final text = [
          for (final a in _shown(store.all)) '[${_day(a.at)} ${clock(a.at)}] ${a.channelName} — ${a.ruleName}: ${a.text.isEmpty ? a.why : a.text}',
        ].join('\n');
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) toast(context, 'لېست کاپي شو');
      case 'clear':
        final ok = await showGlassDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('ټول خبرداري پاک شي؟'),
            content: const Text('ثبت شوي غږونه او ویډیوګانې هم ورسره ړنګېږي. ساتل شوي 📌 پاتې کېږي.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('نه')),
              FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('پاک یې کړئ')),
            ],
          ),
        );
        if (ok == true) store.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LiveBuilder(
      listenable: Listenable.merge([ObservableListenable(app.alerts), app.settings.rules]),
      builder: (context, _) {
        final all = app.alerts.all;
        final shown = _shown(all);
        final rulesOn = app.settings.rules.value.where((r) => r.enabled).length;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                sliver: SliverToBoxAdapter(
                  child: PageTitle(
                    'خبرداري',
                    subtitle: '$rulesOn اصول فعال دي · ${all.length} خبرداري ثبت شوي',
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton.icon(
                        onPressed: () => app.tab.value = Tabs.rules,
                        icon: const Icon(Icons.rule_rounded),
                        label: const Text('اصول'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'نور',
                        onSelected: _menu,
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'seen', child: Text('ټول لوستل شوي وګڼئ')),
                          PopupMenuItem(value: 'copy', child: Text('لېست کاپي کړئ')),
                          PopupMenuDivider(),
                          PopupMenuItem(value: 'clear', child: Text('ټول پاک کړئ…')),
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
              if (all.isNotEmpty) SliverToBoxAdapter(child: _filters(all)),
              if (shown.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: all.isEmpty ? Icons.notifications_active_outlined : Icons.filter_alt_off_rounded,
                    title: all.isEmpty ? 'تر اوسه خبرداری نشته' : 'په دې فلټر کې هېڅ نشته',
                    text: all.isEmpty
                        ? 'کله چې په کوم چینل کې ستاسو د اصولو سره سمې خبرې وشي، متن او غږ یې دلته ثبتېږي. '
                            'یوازې هغه چینلونه کتل کېږي چې ژوندی متن یې روان وي.'
                        : null,
                    actions: [
                      if (all.isEmpty) ...[
                        FilledButton.icon(
                          onPressed: () => app.tab.value = Tabs.rules,
                          icon: const Icon(Icons.rule_rounded),
                          label: const Text('اصول وټاکئ'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => app.tab.value = Tabs.live,
                          icon: const Icon(Icons.subtitles_rounded),
                          label: const Text('چینلونه پیل کړئ'),
                        ),
                      ] else
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _query = '';
                            _severity = null;
                            _rule = _channel = null;
                            _kept = false;
                          }),
                          child: const Text('فلټر لرې کړئ'),
                        ),
                    ],
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final a = shown[i];
                      final day = _day(a.at);
                      final first = i == 0 || _day(shown[i - 1].at) != day;
                      return Column(key: ValueKey(a.id), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (first)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                            child: Text(day, style: Theme.of(context).textTheme.labelMedium),
                          ),
                        _AlertCard(a),
                        const SizedBox(height: 10),
                      ]);
                    },
                  ),
                ),
              SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
            ]),
          ),
        );
      },
    );
  }

  Widget _filters(List<Alert> all) {
    final rules = {for (final a in all) a.ruleId: a.ruleName};
    final channels = {for (final a in all) a.channelId: a.channelName};
    Widget pick(String label, IconData icon, Map<String, String> from, String? now, ValueChanged<String?> set) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: PopupMenuButton<String>(
            tooltip: label,
            onSelected: (v) => setState(() => set(v.isEmpty ? null : v)),
            itemBuilder: (_) => [
              const PopupMenuItem(value: '', child: Text('ټول')),
              for (final e in from.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
            child: Chip(
              avatar: Icon(icon, size: 16),
              label: Text(now == null ? label : from[now] ?? label),
              backgroundColor: now == null ? null : Palette.of(context).accentSoft,
            ),
          ),
        );
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: SizedBox(
          height: 46,
          child: TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.zero,
              hintText: 'په خبردارو کې لټون',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 42,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
          for (final s in Severity.values.reversed)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: FilterChip(
                avatar: Icon(Icons.circle, size: 11, color: severityColor(s)),
                label: Text(severityName(s)),
                selected: _severity == s,
                onSelected: (v) => setState(() => _severity = v ? s : null),
              ),
            ),
          pick('اصل', Icons.rule_rounded, rules, _rule, (v) => _rule = v),
          pick('چینل', Icons.live_tv_rounded, channels, _channel, (v) => _channel = v),
          FilterChip(
            avatar: const Icon(Icons.push_pin_rounded, size: 15),
            label: const Text('ساتل شوي'),
            selected: _kept,
            onSelected: (v) => setState(() => _kept = v),
          ),
          if (_filtered) const SizedBox(width: 6),
        ]),
      ),
    ]);
  }
}

String _day(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  return d == 0
      ? 'نن'
      : d == 1
          ? 'پرون'
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

class _AlertCard extends StatelessWidget {
  const _AlertCard(this.a);
  final Alert a;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final color = severityColor(a.severity);
    final channel = app.catalog.byId(a.channelId);
    void changed() => app.alerts.changed();
    return Panel(
      clip: true,
      child: InkWell(
        onTap: a.seen
            ? null
            : () {
                a.seen = true;
                changed();
              },
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Badge(
              isLabelVisible: !a.seen,
              smallSize: 10,
              backgroundColor: AppColors.live,
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(15)),
                child: Icon(ruleIcon(a.icon), color: a.severity == Severity.warning ? AppColors.warn : color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(a.ruleName, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall)),
                  if (a.count > 1) ...[const SizedBox(width: 6), Tag('×${a.count}', latin: true, tooltip: 'څو ځله')],
                  if (a.mood case final m?) ...[const SizedBox(width: 6), Tag(moodName(m))],
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  if (channel != null) ...[ChannelAvatar(channel, size: 20), const SizedBox(width: 6)],
                  Flexible(
                    child: Text(a.channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                  ),
                  Text('  ·  ', style: t.bodySmall),
                  Text(clock(a.at), style: t.bodySmall?.copyWith(fontFamily: 'Manrope')),
                ]),
                if (a.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectionArea(child: MarkedText(a.text, a.found, whole: true, style: t.bodyLarge?.copyWith(height: 1.7, fontSize: 15.5))),
                ] else if (a.sound case final s?) ...[
                  const SizedBox(height: 6),
                  Text(soundName(s), style: t.bodyMedium),
                ],
                if (a.why.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.auto_awesome_rounded, size: 14, color: AppColors.checking)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(a.why, style: t.bodySmall?.copyWith(height: 1.6))),
                    ]),
                  ),
                if (a.saving)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text('ثبتېږي…', style: t.labelMedium),
                    ]),
                  )
                else if (a.audio != null || a.video != null)
                  Padding(padding: const EdgeInsets.only(top: 10), child: _Evidence(a)),
              ]),
            ),
            PopupMenuButton<String>(
              tooltip: 'اختیارات',
              onSelected: (v) {
                switch (v) {
                  case 'keep':
                    a.kept = !a.kept;
                    changed();
                  case 'copy':
                    Clipboard.setData(ClipboardData(text: '${a.channelName} · ${clock(a.at)}\n${a.ruleName}\n${a.text}\n${a.why}'.trim()));
                    toast(context, 'کاپي شو');
                  case 'open':
                    if (channel != null) {
                      app.open(channel);
                      app.tab.value = Tabs.home;
                    }
                  case 'where':
                    final p = app.alerts.files.pathOf(a.video ?? a.audio ?? '');
                    if (p != null) {
                      Clipboard.setData(ClipboardData(text: p));
                      toast(context, 'د فایل پته کاپي شوه: $p');
                    }
                  case 'delete':
                    app.alerts.remove(a);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(
                        content: const Text('خبرداری ړنګ شو'),
                        duration: const Duration(seconds: 6),
                        action: SnackBarAction(label: 'بېرته یې راولئ', onPressed: () => app.alerts.restore(a)),
                      ));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'keep', child: Text(a.kept ? 'نور یې مه ساتئ' : 'وساتئ (هېڅکله نه پاکېږي)')),
                const PopupMenuItem(value: 'copy', child: Text('متن کاپي کړئ')),
                if (channel != null) const PopupMenuItem(value: 'open', child: Text('چینل پرانیزئ')),
                if (a.audio != null || a.video != null) const PopupMenuItem(value: 'where', child: Text('د فایل پته')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'delete', child: Text('ړنګ کړئ')),
              ],
              icon: Icon(a.kept ? Icons.push_pin_rounded : Icons.more_vert_rounded,
                  size: 20, color: a.kept ? AppColors.saffron : null),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Plays a saved recording. Only one plays at a time, and the channel that
/// is on goes quiet meanwhile.
class _Recording {
  static Player? _player;
  static final now = ValueNotifier<String?>(null);
  static final progress = ValueNotifier<double>(0);
  static bool _muted = false;
  static final _subs = <StreamSubscription<Object?>>[];

  static Future<void> toggle(AppServices app, Alert a) async {
    if (now.value == a.id) return stop(app);
    final path = app.alerts.files.pathOf(a.audio!);
    if (path == null) return;
    final p = _player ??= () {
      final p = Player();
      _subs
        ..add(p.stream.position.listen((at) {
          final d = p.state.duration.inMilliseconds;
          progress.value = d == 0 ? 0 : (at.inMilliseconds / d).clamp(0, 1);
        }))
        ..add(p.stream.completed.listen((done) => done ? stop(app) : null));
      return p;
    }();
    now.value = a.id;
    progress.value = 0;
    if (!app.player.muted.value && app.player.current.value != null) {
      _muted = true;
      unawaited(app.player.toggleMute());
    }
    await p.open(Media(path));
  }

  static void seek(double v) {
    final p = _player;
    if (p != null) p.seek(p.state.duration * v);
  }

  static Future<void> stop(AppServices app) async {
    now.value = null;
    if (_muted) {
      _muted = false;
      if (app.player.muted.value) unawaited(app.player.toggleMute());
    }
    await _player?.stop();
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence(this.a);
  final Alert a;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      if (a.audio != null)
        Expanded(
          child: Container(
            height: 46,
            decoration: ShapeDecoration(color: Palette.of(context).glass, shape: GlassBorder(radius: 23, dark: Palette.of(context).dark)),
            child: ValueListenableBuilder<String?>(
              valueListenable: _Recording.now,
              builder: (context, now, _) {
                final on = now == a.id;
                return Row(children: [
                  const SizedBox(width: 5),
                  Pressable(
                    label: on ? 'ودروئ' : 'ثبت شوی غږ واورئ',
                    onTap: () => _Recording.toggle(app, a),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                      child: Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded, color: scheme.onPrimary, size: 22),
                    ),
                  ),
                  Expanded(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _Recording.progress,
                      builder: (context, v, _) => Slider(value: on ? v : 0, onChanged: on ? _Recording.seek : null),
                    ),
                  ),
                  Text('${a.seconds.round()} ث', style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(width: 14),
                ]);
              },
            ),
          ),
        ),
      if (a.video != null) ...[
        const SizedBox(width: 8),
        FilledButton.tonalIcon(
          onPressed: () => _showVideo(context, a),
          icon: const Icon(Icons.movie_rounded),
          label: const Text('ویډیو'),
        ),
      ],
    ]);
  }
}

Future<void> _showVideo(BuildContext context, Alert a) async {
  final app = AppScope.of(context);
  final path = app.alerts.files.pathOf(a.video!);
  if (path == null) return;
  await _Recording.stop(app);
  final wasOn = !app.player.muted.value && app.player.current.value != null;
  if (wasOn) unawaited(app.player.toggleMute());
  final player = Player();
  final video = VideoController(player);
  unawaited(player.open(Media(path)));
  if (context.mounted) {
    await showGlassDialog<void>(
      context: context,
      builder: (d) => Dialog(
        clipBehavior: Clip.antiAlias,
        backgroundColor: AppColors.stage,
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AspectRatio(aspectRatio: 16 / 9, child: Video(controller: video)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(children: [
                Expanded(
                  child: Text('${a.channelName} · ${clock(a.at)}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
                TextButton(
                    onPressed: () => Navigator.of(d).pop(),
                    child: const Text('بند', style: TextStyle(color: Colors.white))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
  await player.dispose();
  if (wasOn && app.player.muted.value) unawaited(app.player.toggleMute());
}

/// A new warning slides in at the top, over any page, for a few seconds.
class AlertBanner extends StatefulWidget {
  const AlertBanner({super.key, required this.child, required this.onOpen});
  final Widget child;
  final VoidCallback onOpen;

  @override
  State<AlertBanner> createState() => _AlertBannerState();
}

class _AlertBannerState extends State<AlertBanner> {
  late final _app = AppScope.of(context);
  Alert? _alert;
  bool _show = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _app.newAlert.addListener(_new);
  }

  @override
  void dispose() {
    _app.newAlert.removeListener(_new);
    _timer?.cancel();
    super.dispose();
  }

  void _new() {
    final a = _app.newAlert.value;
    if (a == null) return;
    if (_app.settings.alertSound.value) {
      SystemSound.play(SystemSoundType.alert);
      if (a.severity == Severity.urgent) HapticFeedback.heavyImpact();
    }
    setState(() {
      _alert = a;
      _show = true;
    });
    _timer?.cancel();
    _timer = Timer(Duration(seconds: a.severity == Severity.urgent ? 9 : 5), _hide);
  }

  void _hide() {
    _timer?.cancel();
    if (mounted) setState(() => _show = false);
  }

  @override
  Widget build(BuildContext context) {
    final a = _alert;
    final top = MediaQuery.paddingOf(context).top + 8;
    return Stack(children: [
      widget.child,
      if (a != null)
        AnimatedPositioned(
          duration: Motion.slow,
          curve: _show ? Curves.easeOutBack : Curves.easeInCubic,
          top: _show ? top : -140,
          left: 0,
          right: 0,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Dismissible(
                  key: ValueKey(a.id),
                  direction: DismissDirection.up,
                  onDismissed: (_) => setState(() {
                    _show = false;
                    _alert = null;
                  }),
                  child: Glass(
                    radius: 24,
                    tint: Theme.of(context).colorScheme.surface.withValues(alpha: Palette.of(context).dark ? 0.62 : 0.68),
                    child: InkWell(
                      onTap: () {
                        _hide();
                        widget.onOpen();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(color: severityColor(a.severity), borderRadius: BorderRadius.circular(14)),
                            child: Icon(ruleIcon(a.icon), color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text('${a.ruleName} · ${a.channelName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall),
                              Text(a.text.isEmpty ? (a.sound == null ? a.why : soundName(a.sound!)) : a.text,
                                  maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                            ]),
                          ),
                          IconButton(onPressed: _hide, icon: const Icon(Icons.close_rounded, size: 20)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
