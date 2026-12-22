import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/channel.dart';
import '../app/gemini_check.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/engines/model_router.dart';
import '../captions/policy.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '0.7';

/// The key, how text is made and checked, which models are used, video
/// quality, look and your own channels. Two columns on a wide window.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final left = [const _KeyCard(), _AccuracyCard(s), const _ModelsCard()];
    final right = [_VideoCard(s), _LookCard(s), const _CustomChannels(), const _About()];
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth >= 1120;
      Widget column(List<Widget> cards, {int delay = 0}) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: FadeSlideIn(delay: Duration(milliseconds: 40 * (i + delay)), child: cards[i]),
                ),
            ],
          );
      return Scrollbar(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: two ? 1240 : 760),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const PageTitle('تنظیمات', subtitle: 'کیلي، دقت، ماډلونه، کیفیت او بڼه'),
                const SizedBox(height: 16),
                if (two)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: column(left)),
                    const SizedBox(width: 14),
                    Expanded(child: column(right, delay: 1)),
                  ])
                else
                  column([...left, ...right]),
              ]),
            ),
          ),
        ),
      );
    });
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
    _app.tab.value = 0;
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
        return ListenableBuilder(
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
      title: 'بڼه',
      icon: Icons.palette_outlined,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: s.captionSize,
          builder: (context, v, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('د متن اندازه', style: Theme.of(context).textTheme.titleSmall)),
              Tag('${v.round()}', latin: true),
            ]),
            Slider(value: v, min: 14, max: 36, divisions: 11, onChanged: (x) => s.captionSize.value = x),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(14)),
              child: Text('د کابل هوا نن ورېځې ده', style: TextStyle(fontSize: v, height: 1.6)),
            ),
          ]),
        ),
        const SizedBox(height: 14),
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
        Text('ټي وي سیستم $appVersion — افغان تلویزیونونه او راډیوګانې، د ژوندي او سم شوي متن سره.', style: t.bodyMedium),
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
      ],
    );
  }
}
