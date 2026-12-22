import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/channel.dart';
import '../app/gemini_check.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/engines/model_router.dart';
import '../captions/hub.dart';
import '../captions/policy.dart';
import 'brand.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '0.8';

class _Topic {
  const _Topic(this.title, this.text, this.icon, this.cards);
  final String title;
  final String text;
  final IconData icon;
  final List<Widget> Function(Settings s) cards;
}

final _topics = <_Topic>[
  _Topic('کیلي او ماډلونه', 'Gemini API، د ماډلونو حدونه', Icons.key_rounded, (_) => const [_KeyCard(), _ModelsCard()]),
  _Topic('ژوندی متن', 'دقت، د متن اندازه، سندرې', Icons.subtitles_rounded, (s) => [_TextCard(s), _AccuracyCard(s)]),
  _Topic('غږ او ویډیو', 'کیفیت او د انټرنېټ کارول', Icons.high_quality_rounded, (s) => [_VideoCard(s)]),
  _Topic('خبرداري', 'غږ، د ثبت ځای', Icons.notifications_rounded, (s) => [_AlertsCard(s)]),
  _Topic('بڼه او حس', 'رنګ، ښیښه، لړزه', Icons.palette_rounded, (s) => [_LookCard(s)]),
  _Topic('خپل چینلونه', 'د هر جریان پته اضافه کړئ', Icons.add_link_rounded, (_) => const [_CustomChannels()]),
  _Topic('ظرفیت', 'په یو وخت کې څو چینلونه؟', Icons.speed_rounded, (_) => const [_CapacityCard()]),
  _Topic('د اپ په اړه', 'نسخه، لېست، معرفي', Icons.info_rounded, (_) => const [_About()]),
];

/// Settings by subject: a list of subjects, and one open at a time (beside
/// the list on a wide window, as its own page on a phone).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _open = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth >= 820;
      Widget row(int i) {
        final x = _topics[i];
        final on = two && i == _open;
        return Material(
          color: on ? Palette.of(context).accentSoft : (two ? Colors.transparent : scheme.surface),
          borderRadius: BorderRadius.circular(20),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 3, 12, 3),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: pastelFor(x.title, Palette.of(context).dark), borderRadius: BorderRadius.circular(14)),
              child: Icon(x.icon, size: 22, color: pastelInkFor(x.title, Palette.of(context).dark)),
            ),
            title: Text(x.title, style: t.titleSmall),
            subtitle: Text(x.text, style: t.bodySmall),
            trailing: two ? null : const Icon(Icons.chevron_right_rounded),
            onTap: () => two
                ? setState(() => _open = i)
                : Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _TopicPage(x))),
          ),
        );
      }

      final list = ListView(padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + bottom), children: [
        const PageTitle('تنظیمات'),
        const SizedBox(height: 12),
        for (var i = 0; i < _topics.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8), child: row(i)),
      ]);
      if (!two) return list;
      return Row(children: [
        SizedBox(width: 320, child: list),
        Expanded(
          child: _Cards(key: ValueKey(_open), _topics[_open].cards(s)),
        ),
      ]);
    });
  }
}

class _TopicPage extends StatelessWidget {
  const _TopicPage(this.topic);
  final _Topic topic;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(topic.title)),
        body: SafeArea(top: false, child: _Cards(topic.cards(AppScope.of(context).settings))),
      );
}

class _Cards extends StatelessWidget {
  const _Cards(this.cards, {super.key});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
        for (final c in cards)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
            ),
          ),
      ]);
}

/// A switch bound to a setting.
class _Switch extends StatelessWidget {
  const _Switch(this.value, this.title, this.text);
  final ValueNotifier<bool> value;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: value,
        builder: (context, v, _) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(text),
          value: v,
          onChanged: (x) => value.value = x,
        ),
      );
}

class _TextCard extends StatelessWidget {
  const _TextCard(this.s);
  final Settings s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(title: 'لیدل', icon: Icons.format_size_rounded, children: [
      ValueListenableBuilder<double>(
        valueListenable: s.captionSize,
        builder: (context, v, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('د متن اندازه', style: t.titleSmall)),
            Tag('${v.round()}', latin: true),
          ]),
          Slider(value: v.clamp(14, 40), min: 14, max: 40, divisions: 13, onChanged: (x) => s.captionSize.value = x),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Palette.of(context).accentSoft, borderRadius: BorderRadius.circular(18)),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'د کابل هوا '),
                TextSpan(text: 'نن', style: TextStyle(color: Palette.of(context).dark ? AppColors.saffron : AppColors.saffronInk)),
                TextSpan(
                    text: ' ورېځنه ده',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.32))),
              ]),
              style: TextStyle(fontSize: v, height: 1.6, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 6),
      _Switch(s.autoCaptions, 'د هر چینل سره پخپله پیل شي', 'چینل چې پرانیزئ، متن یې هم ورسره پیلېږي.'),
      _Switch(s.showAhead, 'راتلونکې کلمې په خړ رنګ ښکاره کړه', 'متن له غږ څخه مخکې چمتو وي؛ کلمه چې وویل شي، روښانه کېږي.'),
    ]);
  }
}

class _AlertsCard extends StatefulWidget {
  const _AlertsCard(this.s);
  final Settings s;

  @override
  State<_AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends State<_AlertsCard> {
  late final _store = AppScope.of(context).alerts;
  late Future<int> _size = _store.files.size();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(title: 'خبرداري', icon: Icons.notifications_rounded, children: [
      _Switch(widget.s.alertSound, 'د هر خبرداري سره غږ', 'بېړني خبرداري لړزه هم لري.'),
      const SizedBox(height: 6),
      FutureBuilder<int>(
        future: _size,
        builder: (context, f) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ثبت شوي فایلونه'),
          subtitle: Text('${_store.all.length} خبرداري · ${((f.data ?? 0) / 1048576).toStringAsFixed(1)} MB'),
          trailing: OutlinedButton(
            onPressed: () {
              _store.clear();
              setState(() => _size = Future.delayed(const Duration(seconds: 9), _store.files.size));
              toast(context, 'پاک شول؛ 📌 ساتل شوي پاتې دي');
            },
            child: const Text('پاک کړئ'),
          ),
        ),
      ),
      if (_store.files.dir case final d?) SelectableText(d, textDirection: TextDirection.ltr, style: t.bodySmall),
    ]);
  }
}

/// How many channels at once, and what sets the limit.
class _CapacityCard extends StatelessWidget {
  const _CapacityCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    Widget row(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleSmall),
                Text(text, style: t.bodySmall?.copyWith(height: 1.7)),
              ]),
            ),
          ]),
        );
    return _Section(title: 'په یو وخت کې څو چینلونه؟', icon: Icons.speed_rounded, children: [
      LiveBuilder(
        listenable: ObservableListenable(app.hub),
        builder: (context, _) {
          final n = app.hub.sessions.length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('$n', style: t.headlineMedium?.copyWith(fontFamily: 'Manrope')),
              Text('  له ${CaptionHub.maxSessions} څخه اوس لیکل کېږي', style: t.bodyMedium),
            ]),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: n / CaptionHub.maxSessions, minHeight: 8, borderRadius: BorderRadius.circular(8)),
          ]);
        },
      ),
      const SizedBox(height: 10),
      row(Icons.volume_up_rounded, 'اورېدل: ۱ چینل', 'غږ د یوه چینل اورېدل کېږي، چې خبرې سره ګډې نه شي. نور یې یوازې لیکل کېږي.'),
      row(Icons.subtitles_rounded, 'لیکل: تر ${CaptionHub.maxSessions} چینلونو',
          'حد یې د Gemini وړیا کیلي ټاکي، نه ستاسو وسیله: په ازموینو کې یوې وړیا کیلي ۸ همغږي ژوندي لیکنې وساتلې، نهمه یې ونه منله.'),
      row(Icons.network_check_rounded, 'انټرنېټ', 'هره راډیو ۰٫۰۵–۰٫۱۳ Mbit/s، هر تلویزیون چې یوازې لیکل کېږي، تر ټولو ټیټ کیفیت راوړي. اته چینلونه: شاوخوا ۱٫۱ Mbit/s.'),
      row(Icons.memory_rounded, 'سپارښتنه', 'کمپیوټر: تر ۸ پورې (شاوخوا ۶۵۰ MB حافظه). نوی موبایل: ۴. زوړ یا سست موبایل: ۱–۲ (د موبایل شمېرې اټکل دي).'),
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: Palette.of(context).accentSoft, borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 19, color: scheme.primary),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ?trailing,
        ]),
        const SizedBox(height: 12),
        ...children,
      ]),
    );
  }
}

class _KeyCard extends StatefulWidget {
  const _KeyCard();

  @override
  State<_KeyCard> createState() => _KeyCardState();
}

class _KeyCardState extends State<_KeyCard> {
  late final AppServices _app = AppScope.of(context);
  late final _ctrl = TextEditingController(text: _app.settings.apiKey.value);
  bool _show = false;
  bool _busy = false;
  KeyCheck? _result;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final k = _ctrl.text.trim();
    _app.settings.apiKey.value = k;
    setState(() {
      _busy = true;
      _result = null;
    });
    final r = await checkGeminiKey(k, const ['gemini-transcribe-live-1']);
    if (r.ok) {
      // Learn which models this key can use, for the cascade below.
      await ModelRouter.forKey(k).discover(force: true);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _result = r;
      });
    }
  }

  void _tryOnRadio() {
    final c = _app.catalog.byId('radio-rta') ?? _app.catalog.byId('radio-bbc-pashto');
    if (c == null) return;
    _app.settings.apiKey.value = _ctrl.text.trim();
    if (!_app.hub.isOn(c.id)) {
      final err = _app.toggleCaptions(c);
      if (err != null) return toast(context, err);
    }
    _app.player.play(c);
    Navigator.of(context).popUntil((r) => r.isFirst);
    _app.tab.value = Tabs.home;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _result;
    return _Section(
      title: 'Gemini API کیلي',
      icon: Icons.key_rounded,
      children: [
        Text(
          'ژوندی متن د Google Gemini په مرسته جوړېږي. کیلي یوازې په همدې وسیله کې ساتل کېږي.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontFamily: 'Manrope'),
          onChanged: (v) => _app.settings.apiKey.value = v.trim(),
          decoration: InputDecoration(
            hintText: 'AIza…',
            prefixIcon: const Icon(Icons.vpn_key_outlined),
            suffixIcon: IconButton(
              tooltip: _show ? 'پټ' : 'ښکاره',
              icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _busy ? null : _test,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check_circle_outline_rounded),
            label: const Text('کیلي وازمویئ'),
          ),
          OutlinedButton.icon(
            onPressed: _ctrl.text.trim().isEmpty ? null : _tryOnRadio,
            icon: const Icon(Icons.radio_rounded),
            label: const Text('په ملي راډیو کې یې وګورئ'),
          ),
          TextButton.icon(
            onPressed: () =>
                launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('وړیا کیلي واخلئ'),
          ),
        ]),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.enter,
          alignment: AlignmentDirectional.topStart,
          child: r == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (r.ok ? AppColors.ok : Theme.of(context).colorScheme.error).withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(r.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                          color: r.ok ? AppColors.ok : Theme.of(context).colorScheme.error),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SelectableText(
                          r.ok ? 'کیلي سمه ده. لاندې د ماډلونو لېست وګورئ.' : r.message,
                          style: t.bodyMedium,
                        ),
                      ),
                    ]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _AccuracyCard extends StatelessWidget {
  const _AccuracyCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(
      title: 'دقت',
      icon: Icons.verified_rounded,
      children: [
        ValueListenableBuilder<EngineMode>(
          valueListenable: s.engineMode,
          builder: (context, mode, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<EngineMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: EngineMode.auto, label: Text('دقیق'), icon: Icon(Icons.verified_rounded)),
                ButtonSegment(value: EngineMode.live, label: Text('یوازې ژوندی'), icon: Icon(Icons.bolt_rounded)),
                ButtonSegment(value: EngineMode.clips, label: Text('کلپونه'), icon: Icon(Icons.segment_rounded)),
              ],
              selected: {mode},
              onSelectionChanged: (v) => s.engineMode.value = v.first,
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: Motion.medium,
              child: Text(
                key: ValueKey(mode),
                switch (mode) {
                  EngineMode.auto =>
                    'سپارښتنه: کلمې د خبرو سره سم ژوندۍ لیکل کېږي، او چې جمله پای ته ورسېږي، یو قوي موډل یې له غږ سره '
                        'پرتله کوي: غلط اورېدلي توري او املا سموي، د ویناوال خپلې کلمې نه بدلوي. سمې شوې کرښې ✓ نښه لري.',
                  EngineMode.live =>
                    'یوازې ژوندی لیکل (Gemini Live): تر ټولو چټک، خو املا یې نه سمېږي.',
                  EngineMode.clips =>
                    'خبرې په وقفو کې ټوټه کېږي او هره ټوټه قوي موډل ته ځي. ۳–۸ ثانیې ځنډ؛ کلمه په کلمه نه ښکاري.',
                },
                style: t.bodySmall?.copyWith(height: 1.7),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<CheckScope>(
          valueListenable: s.checkScope,
          builder: (context, v, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('ټول چینلونه وڅېړل شي'),
            subtitle: const Text('بند وي: یوازې هغه چینل چې اورېدل کېږي، چې د کیلي حد وسپمول شي.'),
            value: v == CheckScope.all,
            onChanged: (x) => s.checkScope.value = x ? CheckScope.all : CheckScope.heard,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: s.skipSongs,
          builder: (context, v, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('سندرې مه لیکئ'),
            subtitle: const Text('یوازې خالصه موسیقي پرېښودل کېږي؛ د موسیقۍ سره خبرې (خبرونه) بیا هم لیکل کېږي.'),
            value: v,
            onChanged: (x) => s.skipSongs.value = x,
          ),
        ),
        Text('بدلون په راتلونکي ځل چې ژوندی متن پیلېږي، کار کوي.', style: t.labelSmall),
      ],
    );
  }
}

/// The ranked model cascade of the key: which model is used now, which
/// rest and until when.
class _ModelsCard extends StatelessWidget {
  const _ModelsCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<String>(
      valueListenable: app.settings.apiKey,
      builder: (context, key, _) {
        if (key.trim().isEmpty) {
          return const _Section(
            title: 'ماډلونه',
            icon: Icons.layers_rounded,
            children: [Text('کیلي ورکړئ، بیا به دلته د هغې ټول ماډلونه د ځواک په ترتیب ښکاره شي.')],
          );
        }
        final router = ModelRouter.forKey(key.trim());
        return LiveBuilder(
          listenable: ObservableListenable(router),
          builder: (context, _) => _Section(
            title: 'ماډلونه',
            icon: Icons.layers_rounded,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'نوي ماډلونه ولټوئ',
                onPressed: () => router.discover(force: true),
                icon: const Icon(Icons.travel_explore_rounded),
              ),
              IconButton(
                tooltip: 'ټول بیا وازمویئ (دمه پای ته ورسوئ)',
                onPressed: router.wakeAll,
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ]),
            children: [
              Text(
                'تر ټولو قوي موډل لومړی کارېږي. چې حد یې ختم شي، بل یې ځای نیسي، او چې د هغه حد بېرته خلاص شي، '
                'بېرته هغه ته ورګرځي — تر وروستي موډل پورې.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
              ),
              const SizedBox(height: 12),
              _ModelGroup('ژوندی لیکل', router.status(ModelUse.live)),
              const SizedBox(height: 10),
              ValueListenableBuilder<EngineMode>(
                valueListenable: app.settings.engineMode,
                // The check corrects a draft: a speech-to-text-only model
                // cannot, so it serves only the clips mode.
                builder: (context, mode, _) => _ModelGroup(
                  'سمون (له غږ سره پرتله)',
                  router.status(ModelUse.clip),
                  asrIdle: mode != EngineMode.clips,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ModelGroup extends StatelessWidget {
  const _ModelGroup(this.title, this.models, {this.asrIdle = false});

  final String title;
  final List<ModelStatus> models;

  /// Speech-to-text-only models are not used now (they serve the clips mode).
  final bool asrIdle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final firstReady = models.indexWhere((m) => m.ready && !(asrIdle && m.info.asrOnly));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: t.labelLarge),
      const SizedBox(height: 6),
      Container(
        decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (var i = 0; i < models.length; i++)
            _ModelRow(models[i], rank: i + 1, inUse: i == firstReady, idle: asrIdle && models[i].info.asrOnly),
        ]),
      ),
    ]);
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow(this.m, {required this.rank, required this.inUse, this.idle = false});

  final ModelStatus m;
  final int rank;
  final bool inUse;

  /// Not used in this mode (a speech-to-text-only model while lines are checked).
  final bool idle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final until = m.restingUntil;
    final (color, text) = idle
        ? (scheme.onSurfaceVariant, 'یوازې د کلپونو لپاره')
        : m.ready
        ? (inUse ? AppColors.ok : scheme.onSurfaceVariant, inUse ? 'اوس کارېږي' : 'چمتو')
        : (
            AppColors.warn,
            switch (m.reason) {
              RestReason.perMinute => 'د دقیقې حد · ${hourMinute(until!.toLocal())}',
              RestReason.perDay => 'د نن حد ختم · ${hourMinute(until!.toLocal())}',
              RestReason.notInPlan => 'په پلان کې نشته',
              RestReason.overloaded => 'بوخت · ${hourMinute(until!.toLocal())}',
              RestReason.removed => 'لرې شوی',
              RestReason.failing || null => 'ستونزه · ${hourMinute(until!.toLocal())}',
            }
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Row(children: [
        SizedBox(
          width: 22,
          child: Text('$rank', style: t.labelSmall?.copyWith(fontFamily: 'Manrope', color: Palette.of(context).faint)),
        ),
        Expanded(
          child: Text(
            m.info.name,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodySmall?.copyWith(
              fontFamily: 'Manrope',
              fontWeight: inUse ? FontWeight.w800 : FontWeight.w500,
              color: m.ready ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (m.today > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Tooltip(
              message: 'نن: ${m.today} غوښتنې، ${m.ok} بریالۍ'
                  '${m.lastLatency == null ? '' : ' · وروستی ځواب ${seconds(m.lastLatency!)}'}',
              child: Text('${m.ok}/${m.today}', style: t.labelSmall?.copyWith(fontFamily: 'Manrope')),
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color, height: 1.4)),
        ),
      ]),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return _Section(
      title: 'د ویډیو کیفیت',
      icon: Icons.network_check_rounded,
      children: [
        ValueListenableBuilder<StreamQuality>(
          valueListenable: s.quality,
          builder: (context, q, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<StreamQuality>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: StreamQuality.auto, label: Text('اتومات')),
                ButtonSegment(value: StreamQuality.low, label: Text('ټیټ')),
                ButtonSegment(value: StreamQuality.high, label: Text('لوړ')),
                ButtonSegment(value: StreamQuality.audio, label: Text('یوازې غږ')),
              ],
              selected: {q},
              onSelectionChanged: (v) {
                s.quality.value = v.first;
                app.player.applyQuality();
              },
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: Motion.medium,
              child: Text(
                key: ValueKey(q),
                switch (q) {
                  StreamQuality.auto =>
                    'منځنی کیفیت (شاوخوا 480p) پیلېږي؛ که انټرنېټ دوه ځله ودرېږي، پخپله ټیټ کیفیت ته ځي.',
                  StreamQuality.low => 'تر ټولو لږ ډېټا — سست یا ګران انټرنېټ ته.',
                  StreamQuality.high => 'تر ټولو ښه انځور؛ چټک انټرنېټ غواړي.',
                  StreamQuality.audio => 'ویډیو نه راځي، یوازې غږ — لکه راډیو؛ تر ټولو کمه ډېټا.',
                },
                style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

class _LookCard extends StatelessWidget {
  const _LookCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'بڼه او حس',
      icon: Icons.palette_outlined,
      children: [
        ValueListenableBuilder<ThemeMode>(
          valueListenable: s.themeMode,
          builder: (context, m, _) => SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('سیستم'), icon: Icon(Icons.brightness_auto_rounded)),
              ButtonSegment(value: ThemeMode.light, label: Text('روښانه'), icon: Icon(Icons.light_mode_rounded)),
              ButtonSegment(value: ThemeMode.dark, label: Text('تیاره'), icon: Icon(Icons.dark_mode_rounded)),
            ],
            selected: {m},
            onSelectionChanged: (v) => s.themeMode.value = v.first,
          ),
        ),
        const SizedBox(height: 8),
        _Switch(s.effects, 'ښیښه‌يي بڼه', 'د بار تر شا تت انځور. که موبایل مو زوړ یا سست وي، بند یې کړئ.'),
        _Switch(s.haptics, 'د ګوتې لاندې لړزه', 'د تڼیو سره سپکه لړزه (موبایل).'),
      ],
    );
  }
}

class _CustomChannels extends StatefulWidget {
  const _CustomChannels();

  @override
  State<_CustomChannels> createState() => _CustomChannelsState();
}

class _CustomChannelsState extends State<_CustomChannels> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _fm = TextEditingController();
  bool _radio = true;
  final Set<String> _langs = {'ps'};

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _fm.dispose();
    super.dispose();
  }

  void _add() {
    final s = AppScope.of(context).settings;
    final url = _url.text.trim();
    final name = _name.text.trim();
    final uri = Uri.tryParse(url);
    if (name.isEmpty || uri == null || !uri.hasScheme || uri.host.isEmpty) {
      toast(context, 'نوم او سمه پته (https://…) ولیکئ');
      return;
    }
    final f = double.tryParse(foldForSearch(_fm.text).replaceAll('fm', '').trim());
    final c = Channel(
      id: 'custom-${DateTime.now().millisecondsSinceEpoch}',
      kind: _radio ? ChannelKind.radio : ChannelKind.tv,
      name: name,
      langs: _langs.toList(),
      sources: [url],
      fm: f == null ? null : '${f.toStringAsFixed(1)} FM',
      custom: true,
    );
    s.customChannels.value = [...s.customChannels.value, c];
    _name.clear();
    _url.clear();
    _fm.clear();
    toast(context, '«$name» د چینلونو په سر کې اضافه شو');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return _Section(
      title: 'خپل چینل',
      icon: Icons.add_link_rounded,
      children: [
        Text('د هر راډیو یا تلویزیون مستقیم جریان (m3u8، mp3، aac) دلته اضافه کېدای شي.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'نوم')),
        const SizedBox(height: 8),
        TextField(
          controller: _url,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'د جریان پته', hintText: 'https://…/stream.m3u8'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _fm,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'FM څپه (اختیاري)', hintText: '105.2'),
            ),
          ),
          const SizedBox(width: 8),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('راډیو')),
              ButtonSegment(value: false, label: Text('TV')),
            ],
            selected: {_radio},
            onSelectionChanged: (v) => setState(() => _radio = v.first),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final l in ['ps', 'fa', 'en', 'ar', 'ur'])
            FilterChip(
              label: Text(langName(l)),
              selected: _langs.contains(l),
              onSelected: (v) => setState(() => v ? _langs.add(l) : _langs.remove(l)),
            ),
        ]),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: const Text('اضافه')),
        ),
        ValueListenableBuilder<List<Channel>>(
          valueListenable: s.customChannels,
          builder: (context, list, _) => Column(children: [
            for (final c in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ChannelAvatar(c, size: 36),
                title: Text(c.name),
                subtitle: Text(c.sources.first,
                    maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
                trailing: IconButton(
                  tooltip: 'لرې کړئ',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => s.customChannels.value = [...list]..remove(c),
                ),
              ),
          ]),
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return _Section(
      title: 'د اپ په اړه',
      icon: Icons.info_outline_rounded,
      children: [
        Text('$appName $appVersion — افغان تلویزیونونه او راډیوګانې، د ژوندي او سم شوي متن سره.', style: t.bodyMedium),
        const SizedBox(height: 4),
        ListenableBuilder(
          listenable: app.catalog,
          builder: (context, _) => Text(
            'د چینلونو لېست: ${app.catalog.updated} · ${app.catalog.channels.length} چینلونه',
            style: t.bodySmall,
          ),
        ),
        if (app.transcriptDir != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText('ژوندی متن دلته ساتل کېږي: ${app.transcriptDir}', style: t.bodySmall),
          ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () async {
              final ok = await app.catalog.refresh(app.settings.prefs);
              if (context.mounted) toast(context, ok ? 'لېست نوی شو' : 'لېست همدا وروستی دی');
            },
            icon: const Icon(Icons.sync_rounded),
            label: const Text('د چینلونو لېست نوی کړئ'),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              app.settings.introSeen.value = false;
            },
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: const Text('د اپ معرفي بیا وګورئ'),
          ),
        ),
      ],
    );
  }
}
