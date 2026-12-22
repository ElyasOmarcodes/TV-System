import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/channel.dart';
import '../app/gemini_check.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/policy.dart';
import 'theme.dart';
import 'widgets.dart';

/// Only what live captions need: the key, how to caption, text size,
/// look, and your own stream addresses.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('تنظیمات', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const _KeyCard(),
              const SizedBox(height: 12),
              _EngineCard(s),
              const SizedBox(height: 12),
              _LookCard(s),
              const SizedBox(height: 12),
              const _CustomChannels(),
              const SizedBox(height: 12),
              const _About(),
            ]),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.icon});

  final String title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
            ],
            Text(title, style: Theme.of(context).textTheme.titleMedium),
          ]),
          const SizedBox(height: 10),
          ...children,
        ]),
      ),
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
    _app.settings.apiKey.value = _ctrl.text.trim();
    setState(() {
      _busy = true;
      _result = null;
    });
    final e = _app.settings.engine;
    final r = await checkGeminiKey(_ctrl.text, [e.liveModel, e.clipModel]);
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
    _app.tab.value = 1;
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
          'ژوندی متن د Google Gemini په مرسته جوړېږي. خپله کیلي دلته ولګوئ. '
          'کیلي یوازې په همدې وسیله کې ساتل کېږي.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 10),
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
        const SizedBox(height: 10),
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
            onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('وړیا کیلي واخلئ'),
          ),
        ]),
        if (r != null) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(r.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                color: r.ok ? AppColors.ok : Theme.of(context).colorScheme.error),
            const SizedBox(width: 8),
            Expanded(child: SelectableText(r.message, style: t.bodyMedium)),
          ]),
          for (final m in r.models.entries)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 32, top: 2),
              child: Text('${m.value ? '✓' : '✗'}  ${m.key}',
                  textDirection: TextDirection.ltr, style: t.bodySmall?.copyWith(fontFamily: 'Manrope')),
            ),
        ],
      ],
    );
  }
}

class _EngineCard extends StatelessWidget {
  const _EngineCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(
      title: 'متن څنګه جوړ شي',
      icon: Icons.tune_rounded,
      children: [
        ValueListenableBuilder<EngineMode>(
          valueListenable: s.engineMode,
          builder: (context, mode, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SegmentedButton<EngineMode>(
              segments: const [
                ButtonSegment(value: EngineMode.auto, label: Text('اتومات'), icon: Icon(Icons.auto_awesome_rounded)),
                ButtonSegment(value: EngineMode.live, label: Text('ژر'), icon: Icon(Icons.bolt_rounded)),
                ButtonSegment(value: EngineMode.clips, label: Text('کلپونه'), icon: Icon(Icons.segment_rounded)),
              ],
              selected: {mode},
              onSelectionChanged: (v) => s.engineMode.value = v.first,
            ),
            const SizedBox(height: 8),
            Text(
              switch (mode) {
                EngineMode.auto =>
                  'سپارښتنه: ټول چینلونه په «ژر» (Gemini Live) لیکل کېږي. کلمې د خبرو سره ښکاري او هره ټوټه د وقفې نه شاوخوا نیمه ثانیه وروسته سمه کېږي. ژبه (پښتو، دري، اردو، انګلیسي) پخپله پېژني.',
                EngineMode.live =>
                  'Gemini Transcribe Live: کلمه په کلمه؛ وروستی متن د وقفې نه شاوخوا نیمه ثانیه وروسته. په وړیا کچه یې په دقیقه کې د غوښتنو حد نشته.',
                EngineMode.clips =>
                  'خبرې د وقفو پر ځای پرې کېږي او هره ټوټه Gemini ته ځي؛ ۲–۸ ثانیې ځنډ. وړیا کچه: هر ماډل په دقیقه کې ۱۵ غوښتنې، چې ټول چینلونه یې سره وېشي.',
              },
              style: t.bodySmall,
            ),
          ]),
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<bool>(
          valueListenable: s.transcribeMusic,
          builder: (context, v, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('د سندرو متن هم'),
            subtitle: const Text('په عادي ډول موسیقي نه لیکل کېږي (پیسې سپمول کېږي).'),
            value: v,
            onChanged: (x) => s.transcribeMusic.value = x,
          ),
        ),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('ماډلونه (پرمختللي)', style: t.titleSmall),
            children: [
              _ModelField(label: 'ژر (Live) ماډل', value: s.liveModel),
              const SizedBox(height: 8),
              _ModelField(label: 'کلپ ماډل', value: s.clipModel),
              const SizedBox(height: 6),
              Text('نوې تنظیمات په راتلونکي ځل چې ژوندی متن پیلېږي، کار کوي.', style: t.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModelField extends StatefulWidget {
  const _ModelField({required this.label, required this.value});

  final String label;
  final ValueNotifier<String> value;

  @override
  State<_ModelField> createState() => _ModelFieldState();
}

class _ModelFieldState extends State<_ModelField> {
  late final _c = TextEditingController(text: widget.value.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        textDirection: TextDirection.ltr,
        style: const TextStyle(fontFamily: 'Manrope'),
        decoration: InputDecoration(labelText: widget.label),
        onChanged: (v) => widget.value.value = v.trim(),
      );
}

class _LookCard extends StatelessWidget {
  const _LookCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'لیدل',
      icon: Icons.text_fields_rounded,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: s.captionSize,
          builder: (context, v, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('د متن اندازه', style: Theme.of(context).textTheme.titleSmall),
            Slider(value: v, min: 14, max: 36, divisions: 11, label: v.round().toString(),
                onChanged: (x) => s.captionSize.value = x),
            Text('د کابل هوا نن ورېځې ده', style: TextStyle(fontSize: v, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: s.themeMode,
          builder: (context, m, _) => SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('سیستم')),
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
      toast(context, 'نوم او سم پته (https://…) ولیکئ');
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
      title: 'خپل چینل اضافه کړئ',
      icon: Icons.add_link_rounded,
      children: [
        Text('د هر راډیو یا تلویزیون مستقیم جریان (m3u8، mp3، aac) دلته اضافه کېدای شي.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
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
            segments: const [
              ButtonSegment(value: true, label: Text('راډیو')),
              ButtonSegment(value: false, label: Text('TV')),
            ],
            selected: {_radio},
            onSelectionChanged: (v) => setState(() => _radio = v.first),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final l in ['ps', 'fa', 'en', 'ar', 'ur'])
            FilterChip(
              label: Text(langName(l)),
              selected: _langs.contains(l),
              onSelected: (v) => setState(() => v ? _langs.add(l) : _langs.remove(l)),
            ),
        ]),
        const SizedBox(height: 10),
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
                leading: Icon(c.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded),
                title: Text(c.name),
                subtitle: Text(c.sources.first, maxLines: 1, overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr),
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
        Text('ټي وي سیستم 0.6 — افغان تلویزیونونه او راډیوګانې، د ژوندي متن سره.', style: t.bodyMedium),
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
        const SizedBox(height: 8),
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
