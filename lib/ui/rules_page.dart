import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../rules/rule.dart';
import '../rules/templates.dart';
import '../rules/words.dart';
import 'alerts_page.dart' show severityColor;
import 'glass.dart';
import 'icons.dart';
import 'live_page.dart' show addChannels;
import 'theme.dart';
import 'widgets.dart';

/// What the app watches for. Rules are picked from ready-made ones, or
/// written; each can be changed in every detail.
class RulesPage extends StatelessWidget {
  const RulesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<List<Rule>>(
      valueListenable: app.settings.rules,
      builder: (context, rules, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              sliver: SliverToBoxAdapter(
                child: PageTitle(
                  'اصول',
                  subtitle: 'چې دا ومومي، خبر مو کړي او ثبت یې کړي',
                  trailing: TextButton.icon(
                    onPressed: () => app.tab.value = Tabs.alerts,
                    icon: const Icon(Icons.notifications_rounded),
                    label: const Text('خبرداري'),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: SliverToBoxAdapter(
                child: Row(children: [
                  Expanded(
                    child: _Big(
                      'له نمونو یې وټاکئ',
                      '${templateById.length} چمتو اصول',
                      Icons.auto_awesome_mosaic_rounded,
                      filled: true,
                      onTap: () => pickTemplates(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Big(
                      'خپل اصل جوړ کړئ',
                      'کلمې، موضوع، احساس، غږ',
                      Icons.edit_note_rounded,
                      onTap: () => editRule(context, null),
                    ),
                  ),
                ]),
              ),
            ),
            if (rules.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: EmptyState(
                    icon: Icons.rule_rounded,
                    title: 'لا هېڅ اصل نشته',
                    text: 'له نمونو یو یا څو وټاکئ؛ لکه «بېړني خبرونه»، «د قهر خبرې» یا «ټلیفوني اړیکه».',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 540,
                    mainAxisExtent: 112,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemCount: rules.length,
                  itemBuilder: (context, i) => _RuleCard(rules[i], key: ValueKey(rules[i].id)),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.paddingOf(context).bottom),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    'اصول په هغو چینلونو کار کوي چې ژوندی متن یې روان وي. کلمې او غږونه پر خپله وسیله سملاسي موندل کېږي؛ '
                    'موضوع او احساس Gemini په هره نیمه دقیقه کې یو ځل ارزوي.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
                  ),
                  TextButton.icon(
                    onPressed: () => addChannels(context),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('د کتلو چینلونه زیات کړئ'),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.title, this.text, this.icon, {required this.onTap, this.filled = false});
  final String title;
  final String text;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = filled ? Colors.white : scheme.onSurface;
    return Pressable(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 112,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: scheme.surface,
          gradient: filled
              ? const LinearGradient(
                  begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF3B5BEF), AppColors.lapis, AppColors.lapisDeep])
              : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: filled ? AppColors.saffron : scheme.primary, size: 26),
          const Spacer(),
          Text(title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 15, height: 1.4)),
          Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ink.withValues(alpha: 0.72), fontSize: 12, height: 1.4)),
        ]),
      ),
    );
  }
}

/// A rule in one sentence.
String describe(Rule r, AppServices app) {
  final what = [
    if (r.words.isNotEmpty) r.words.length <= 3 ? 'کلمې «${r.words.join('»، «')}»' : 'کلمې «${r.words.take(2).join('»، «')}» او ${r.words.length - 2} نورې',
    if (r.topic.trim().isNotEmpty) 'موضوع: ${r.topic.trim()}',
    if (r.moods.isNotEmpty) 'احساس: ${r.moods.map(moodName).join('، ')}',
    if (r.sounds.isNotEmpty) '${r.sounds.map(soundName).join('، ')} (${r.soundSeconds} ث)',
  ];
  return what.isEmpty ? 'لا هېڅ شرط نه لري' : what.join(r.join == JoinMode.all ? ' او ' : ' یا ');
}

String _minute(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

class _RuleCard extends StatelessWidget {
  const _RuleCard(this.r, {super.key});
  final Rule r;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final color = severityColor(r.severity);
    return Panel(
      clip: true,
      child: InkWell(
        onTap: () => editRule(context, r),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 10, 10),
          child: AnimatedOpacity(
            opacity: r.enabled ? 1 : 0.5,
            duration: Motion.fast,
            child: Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
                child: Icon(ruleIcon(r.icon), color: r.severity == Severity.warning ? AppColors.warn : color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                  Text(describe(r, app), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                  const SizedBox(height: 5),
                  Row(children: [
                    Icon(
                        switch (r.evidence) {
                          Evidence.text => Icons.notes_rounded,
                          Evidence.audio => Icons.mic_rounded,
                          Evidence.video => Icons.movie_rounded,
                        },
                        size: 14,
                        color: t.labelSmall?.color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        [
                          evidenceName(r.evidence),
                          r.channels.isEmpty ? 'ټول چینلونه' : '${r.channels.length} چینلونه',
                          if (r.fromMinute != null && r.toMinute != null) '${_minute(r.fromMinute!)}–${_minute(r.toMinute!)}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.labelSmall,
                      ),
                    ),
                  ]),
                ]),
              ),
              Switch(
                value: r.enabled,
                onChanged: (v) {
                  buzz(context);
                  app.settings.saveRule(r.copyWith(enabled: v));
                },
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

String evidenceName(Evidence e) => switch (e) {
      Evidence.text => 'یوازې متن',
      Evidence.audio => 'متن + غږ',
      Evidence.video => 'متن + غږ + ویډیو',
    };

/// Ready-made rules by subject; any number can be marked.
Future<void> pickTemplates(BuildContext context) async {
  final page = MaterialPageRoute<void>(builder: (_) => const TemplatesPage());
  await Navigator.of(context).push(page);
}

class TemplatesPage extends StatefulWidget {
  const TemplatesPage({super.key});

  @override
  State<TemplatesPage> createState() => _TemplatesPageState();
}

class _TemplatesPageState extends State<TemplatesPage> {
  late final _app = AppScope.of(context);
  late final Set<String> _have = {for (final r in _app.settings.rules.value) ?r.template};
  final _new = <String>{};
  String _query = '';

  void _add() {
    // In the order of the list, before the ones already there.
    for (final id in templateById.keys.toList().reversed) {
      if (_new.contains(id)) _app.settings.saveRule(templateById[id]!);
    }
    Navigator.of(context).pop();
    toast(context, '${_new.length} اصول زیات شول');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('چمتو اصول')),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: AnimatedScale(
        scale: _new.isEmpty ? 0 : 1,
        duration: Motion.medium,
        curve: Motion.enter,
        child: FloatingActionButton.extended(
          onPressed: _new.isEmpty ? null : _add,
          icon: const Icon(Icons.check_rounded),
          label: Text('${_new.length} زیات کړئ'),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 100), children: [
            Text('یو یا څو وټاکئ؛ وروسته یې هر ډول بدلولی شئ.', style: t.bodySmall),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: const InputDecoration(hintText: 'لټون: ټاکنې، بیې، زلزله…', prefixIcon: Icon(Icons.search_rounded)),
            ),
            for (final g in ruleTemplates)
              if ([
                for (final r in g.rules)
                  if (_query.isEmpty || r.name.contains(_query) || r.topic.contains(_query) || r.words.any((w) => w.contains(_query))) r
              ]
                  case final shown when shown.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
                  child: Row(children: [
                    Icon(ruleIcon(g.icon), size: 20, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(g.name, style: t.titleMedium)),
                    TextButton(
                      onPressed: () => setState(() {
                        final ids = {for (final r in shown) r.id}.difference(_have);
                        _new.containsAll(ids) ? _new.removeAll(ids) : _new.addAll(ids);
                      }),
                      child: const Text('ټول'),
                    ),
                  ]),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final r in shown) _choice(r)]),
              ],
          ]),
        ),
      ),
    );
  }

  Widget _choice(Rule r) {
    final have = _have.contains(r.id);
    final on = have || _new.contains(r.id);
    final scheme = Theme.of(context).colorScheme;
    return Pressable(
      scale: 0.95,
      selected: on,
      label: describe(r, _app),
      onTap: have ? null : () => setState(() => _new.remove(r.id) || _new.add(r.id)),
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 14, 9),
        decoration: BoxDecoration(
          color: on ? (have ? Palette.of(context).sunken : Palette.of(context).accentSoft) : scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: on && !have ? scheme.primary : Colors.transparent, width: 1.6),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? Icons.check_circle_rounded : ruleIcon(r.icon),
              size: 20, color: on ? (have ? Palette.of(context).faint : scheme.primary) : severityColor(r.severity)),
          const SizedBox(width: 8),
          Text(r.name,
              style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.4, color: have ? scheme.onSurfaceVariant : scheme.onSurface)),
        ]),
      ),
    );
  }
}

Future<void> editRule(BuildContext context, Rule? r) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RuleEditor(r)));

/// Every detail of a rule: when it fits, where, and what is saved.
class RuleEditor extends StatefulWidget {
  const RuleEditor(this.rule, {super.key});
  final Rule? rule;

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  late final _app = AppScope.of(context);
  late Rule _r = widget.rule ??
      Rule(id: 'my-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}', name: '', icon: 'star');
  late final _name = TextEditingController(text: _r.name);
  late final _topic = TextEditingController(text: _r.topic);
  final _try = TextEditingController();

  void _set(Rule r) => setState(() => _r = r);

  @override
  void dispose() {
    _name.dispose();
    _topic.dispose();
    _try.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final r = _r.copyWith(
      name: name.isEmpty ? (_r.words.firstOrNull ?? (_topic.text.trim().isEmpty ? 'زما اصل' : _topic.text.trim())) : name,
      topic: _topic.text.trim(),
    );
    if (r.empty) return toast(context, 'لږ تر لږه یو شرط ورکړئ: کلمه، موضوع، احساس یا غږ.');
    _app.settings.saveRule(r);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final when = [
      _box('کلمې یا جملې', Icons.text_fields_rounded, 'کومه یوه یې چې وویل شي. د کلمې پای بدلېدای شي: «کابل» به «کابله» هم ومومي.', [
        _Words(_r.words, hint: 'کلمه ولیکئ او + کېکاږئ', onChanged: (w) => _set(_r.copyWith(words: w))),
        if (_r.words.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('خو نه، که دا هم وویل شي:', style: t.labelMedium),
          const SizedBox(height: 6),
          _Words(_r.exclude, hint: 'استثنا (اختیاري)', onChanged: (w) => _set(_r.copyWith(exclude: w))),
        ],
      ]),
      _box('د بحث موضوع', Icons.topic_rounded, 'په خپلو خبرو یې ولیکئ؛ که دقیقې کلمې ونه ویل شي هم، موضوع پېژندل کېږي.', [
        TextField(
          controller: _topic,
          minLines: 1,
          maxLines: 3,
          onChanged: (v) => _set(_r.copyWith(topic: v)),
          decoration: const InputDecoration(hintText: 'لکه: د کابل د اوبو ستونزه'),
        ),
      ]),
      _box('د خبرو احساس', Icons.mood_rounded, 'د غږ له څرنګوالي او خبرو دواړو معلومېږي.', [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in Mood.values)
            FilterChip(
              label: Text(moodName(m)),
              selected: _r.moods.contains(m),
              onSelected: (v) => _set(_r.copyWith(moods: v ? {..._r.moods, m} : ({..._r.moods}..remove(m)))),
            ),
        ]),
      ]),
      _box('غږ', Icons.graphic_eq_rounded, 'هغه څه چې بې له کلمو اورېدل کېږي.', [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in SoundEvent.values)
            FilterChip(
              label: Text(soundName(s)),
              selected: _r.sounds.contains(s),
              onSelected: (v) => _set(_r.copyWith(sounds: v ? {..._r.sounds, s} : ({..._r.sounds}..remove(s)))),
            ),
        ]),
        if (_r.sounds.isNotEmpty)
          _slider('لږ تر لږه دومره وخت دوام وکړي', _r.soundSeconds, 2, 120, 'ث', (v) => _set(_r.copyWith(soundSeconds: v))),
      ]),
      if ([_r.words.isNotEmpty, _r.topic.trim().isNotEmpty, _r.moods.isNotEmpty, _r.sounds.isNotEmpty].where((x) => x).length > 1)
        _box('شرطونه څنګه یو ځای شي؟', Icons.join_inner_rounded, null, [
          SegmentedButton<JoinMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: JoinMode.any, label: Text('یو یې هم بس دی')),
              ButtonSegment(value: JoinMode.all, label: Text('ټول باید وي')),
            ],
            selected: {_r.join},
            onSelectionChanged: (v) => _set(_r.copyWith(join: v.first)),
          ),
        ]),
    ];
    final then = [
      _box('څه ثبت شي؟', Icons.save_rounded, null, [
        SegmentedButton<Evidence>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: Evidence.text, label: Text('متن'), icon: Icon(Icons.notes_rounded)),
            ButtonSegment(value: Evidence.audio, label: Text('+ غږ'), icon: Icon(Icons.mic_rounded)),
            ButtonSegment(value: Evidence.video, label: Text('+ ویډیو'), icon: Icon(Icons.movie_rounded)),
          ],
          selected: {_r.evidence},
          onSelectionChanged: (v) => _set(_r.copyWith(evidence: v.first)),
        ),
        if (_r.evidence != Evidence.text) ...[
          _slider('مخکې له خبرې', _r.before, 0, 60, 'ث', (v) => _set(_r.copyWith(before: v))),
          _slider('وروسته له خبرې', _r.after, 0, 60, 'ث', (v) => _set(_r.copyWith(after: v))),
        ],
        if (_r.evidence == Evidence.video)
          Text('ویډیو یوازې د هغه تلویزیون ثبتېږي چې همدا اوس یې ګورئ؛ د نورو یوازې غږ.', style: t.bodySmall),
      ]),
      _box('څومره مهم دی؟', Icons.priority_high_rounded, null, [
        SegmentedButton<Severity>(
          showSelectedIcon: false,
          segments: [
            for (final s in Severity.values)
              ButtonSegment(value: s, label: Text(severityName(s)), icon: Icon(Icons.circle, size: 12, color: severityColor(s))),
          ],
          selected: {_r.severity},
          onSelectionChanged: (v) => _set(_r.copyWith(severity: v.first)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('سملاسي مې خبر کړه'),
          subtitle: const Text('د پردې په سر کې ښکاره شي'),
          value: _r.notify,
          onChanged: (v) => _set(_r.copyWith(notify: v)),
        ),
        _slider('تکرارونه یو ځای کړه تر', _r.quiet, 0, 600, 'ث', (v) => _set(_r.copyWith(quiet: v)), step: 30),
      ]),
      _box('چیرې او کله؟', Icons.schedule_rounded, null, [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.live_tv_rounded),
          title: const Text('چینلونه'),
          subtitle: Text(_r.channels.isEmpty
              ? 'ټول هغه چې ژوندی متن یې روان وي'
              : _r.channels.map((id) => _app.catalog.byId(id)?.name ?? id).join('، ')),
          trailing: const Icon(Icons.chevron_left_rounded),
          onTap: _pickChannels,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.access_time_rounded),
          title: const Text('یوازې په ټاکلي وخت کې'),
          subtitle: _r.fromMinute == null ? null : Text('${_minute(_r.fromMinute!)} – ${_minute(_r.toMinute!)}'),
          value: _r.fromMinute != null,
          onChanged: (v) => v ? _pickHours() : _set(_r.copyWith(hours: () => null)),
        ),
      ]),
      _box('ازموینه', Icons.science_rounded, 'یوه جمله ولیکئ او وګورئ چې کلمې یې موندل کېږي که نه.', [
        TextField(
          controller: _try,
          onChanged: (_) => setState(() {}),
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'د ازموینې متن'),
        ),
        if (_try.text.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final hits = findWords(_try.text, _r.words);
            final not = findWords(_try.text, _r.exclude);
            final ok = hits.isNotEmpty && not.isEmpty;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MarkedText(_try.text, [for (final h in hits) _try.text.substring(h.start, h.end)]),
              const SizedBox(height: 4),
              Text(ok ? '✓ خبرداری به جوړ شي' : (not.isNotEmpty ? 'استثنا وموندل شوه؛ خبرداری نه جوړېږي' : 'کلمه ونه موندل شوه'),
                  style: t.labelMedium?.copyWith(color: ok ? AppColors.ok : AppColors.warn)),
            ]);
          }),
        ],
      ]),
    ];
    Widget col(List<Widget> c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.rule == null ? 'نوی اصل' : 'د اصل سمون'),
        actions: [
          if (widget.rule != null)
            IconButton(
              tooltip: 'ړنګ کړئ',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () {
                final old = widget.rule!;
                _app.settings.removeRule(old.id);
                final messenger = ScaffoldMessenger.of(context);
                Navigator.of(context).pop();
                messenger.showSnackBar(SnackBar(
                  content: Text('«${old.name}» ړنګ شو'),
                  action: SnackBarAction(label: 'بېرته یې راولئ', onPressed: () => _app.settings.saveRule(old)),
                ));
              },
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: FilledButton(key: const Key('save-rule'), onPressed: _save, child: const Text('وساتئ')),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1100 : 680),
              child: col([
                Panel(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Pressable(
                      label: 'انځور بدل کړئ',
                      onTap: _pickIcon,
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                            color: severityColor(_r.severity).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(18)),
                        child: Icon(ruleIcon(_r.icon),
                            size: 28, color: _r.severity == Severity.warning ? AppColors.warn : severityColor(_r.severity)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        TextField(
                          controller: _name,
                          style: t.titleMedium,
                          decoration: const InputDecoration(hintText: 'د اصل نوم'),
                        ),
                        const SizedBox(height: 6),
                        Text('کله چې: ${describe(_r, _app)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: col(when)),
                    const SizedBox(width: 12),
                    Expanded(child: col(then)),
                  ])
                else ...[
                  ...when,
                  ...then,
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _box(String title, IconData icon, String? help, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Panel(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
            ]),
            if (help != null)
              Padding(padding: const EdgeInsets.only(top: 2), child: Text(help, style: Theme.of(context).textTheme.bodySmall)),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );

  Widget _slider(String label, int v, int min, int max, String unit, ValueChanged<int> set, {int step = 1}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(flex: 2, child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          Expanded(
            flex: 3,
            child: Slider(
              value: v.clamp(min, max).toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: (max - min) ~/ step,
              onChanged: (x) => set(x.round()),
            ),
          ),
          SizedBox(width: 46, child: Text('$v $unit', textAlign: TextAlign.end)),
        ]),
      );

  Future<void> _pickIcon() async {
    final v = await showDialog<String>(
      context: context,
      builder: (d) => Dialog(
        child: SizedBox(
          width: 400,
          height: 420,
          child: GridView.extent(padding: const EdgeInsets.all(14), maxCrossAxisExtent: 62, children: [
            for (final e in ruleIcons.entries)
              IconButton(onPressed: () => Navigator.of(d).pop(e.key), isSelected: _r.icon == e.key, icon: Icon(e.value, size: 26)),
          ]),
        ),
      ),
    );
    if (v != null) _set(_r.copyWith(icon: v));
  }

  Future<void> _pickHours() async {
    final a = await showTimePicker(
        context: context, helpText: 'له کومه وخته؟', initialTime: const TimeOfDay(hour: 18, minute: 0));
    if (a == null || !mounted) return;
    final b = await showTimePicker(
        context: context, helpText: 'تر کومه وخته؟', initialTime: TimeOfDay(hour: (a.hour + 2) % 24, minute: a.minute));
    if (b == null) return;
    _set(_r.copyWith(hours: () => (a.hour * 60 + a.minute, b.hour * 60 + b.minute)));
  }

  Future<void> _pickChannels() async {
    final chosen = {..._r.channels};
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: const Text('په کومو چینلونو کې؟'),
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          content: SizedBox(
            width: 420,
            height: 440,
            child: ListView(children: [
              CheckboxListTile(
                title: const Text('ټول چینلونه'),
                value: chosen.isEmpty,
                onChanged: (_) => set(chosen.clear),
              ),
              const Divider(),
              for (final c in _app.catalog.channels)
                CheckboxListTile(
                  secondary: ChannelAvatar(c, size: 34),
                  title: Text(c.name),
                  value: chosen.contains(c.id),
                  onChanged: (v) => set(() => v! ? chosen.add(c.id) : chosen.remove(c.id)),
                ),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.of(d).pop(), child: const Text('سمه ده'))],
        ),
      ),
    );
    _set(_r.copyWith(channels: chosen));
  }
}

/// Words as chips, with a field to add more.
class _Words extends StatefulWidget {
  const _Words(this.words, {required this.onChanged, required this.hint});
  final List<String> words;
  final ValueChanged<List<String>> onChanged;
  final String hint;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  final _c = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final now = [
      for (final w in _c.text.split(RegExp('[،,\n]')))
        if (w.trim().isNotEmpty && !widget.words.contains(w.trim())) w.trim(),
    ];
    _c.clear();
    _focus.requestFocus();
    if (now.isNotEmpty) widget.onChanged([...widget.words, ...now]);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _c,
          focusNode: _focus,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            hintText: widget.hint,
            suffixIcon: IconButton(tooltip: 'زیات یې کړئ', onPressed: _add, icon: const Icon(Icons.add_circle_rounded)),
          ),
        ),
        if (widget.words.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in widget.words)
                InputChip(
                  label: Text(w),
                  onDeleted: () => widget.onChanged([for (final x in widget.words) if (x != w) x]),
                ),
            ]),
          ),
      ]);
}
