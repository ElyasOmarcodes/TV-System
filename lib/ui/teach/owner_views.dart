import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/scope.dart';
import '../../teach/class_room.dart';
import '../../teach/teacher.dart';
import '../brand.dart';
import '../glass.dart';
import '../theme.dart';
import '../widgets.dart';
import 'parts.dart';
import 'pieces.dart';

/// Loads something of the owner's when it is shown, and again on demand.
mixin _Asks<W extends StatefulWidget, T> on State<W> {
  late final Teacher teacher = AppScope.of(context).teacher;
  T? value;
  String? trouble;

  Future<T> ask();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final v = await ask();
      if (!mounted) return;
      setState(() {
        value = v;
        trouble = null;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  Future<void> open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (!mounted) return;
    unawaited(teacher.refresh());
    await load();
  }
}

class _Face extends StatelessWidget {
  const _Face(this.p);
  final Person p;

  @override
  Widget build(BuildContext context) {
    final dark = Palette.of(context).dark;
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: pastelFor(p.id, dark), borderRadius: BorderRadius.circular(15)),
      child: Text(p.name.characters.first, style: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, color: pastelInkFor(p.id, dark))),
    );
  }
}

/// What waits for the owner's yes, person by person.
class ReviewView extends StatefulWidget {
  const ReviewView({super.key, required this.toPeople});

  final VoidCallback toPeople;

  @override
  State<ReviewView> createState() => _ReviewViewState();
}

class _ReviewViewState extends State<ReviewView> with _Asks<ReviewView, List<Person>> {
  @override
  Future<List<Person>> ask() => teacher.room.people();

  Future<void> _all(Person p, bool yes) async {
    final n = p.waiting.clips;
    final ok = yes
        ? await sure(context, 'د ${p.name} ټولې $n ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي. ښه به وي چې لږ تر لږه څو یې واورئ.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'د ${p.name} ټولې $n ټوټې رد کړئ؟', '${p.name} به یې بیا سمولای شي.', 'ټولې رد کړئ');
    if (!ok || !mounted) return;
    if (await attempt(context, () => teacher.room.judge(who: p.id, yes: yes))) {
      unawaited(teacher.refresh());
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Loaded<List<Person>>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, all) {
          final t = Theme.of(context).textTheme;
          final some = [for (final p in all) if (p.waiting.clips > 0) p];
          if (some.isEmpty) {
            final alone = !all.any((p) => p.invite != null);
            return [
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: EmptyState(
                  icon: Icons.inbox_rounded,
                  title: 'اوس د کتلو څه نشته',
                  text: alone ? 'لومړی خپل ملګري ور وبولئ. د هغوی کار به دلته راځي.' : 'چې کارکوونکي څه واستوي، دلته به یې واورئ، ومنئ یا رد کړئ.',
                  actions: [
                    if (alone) FilledButton.icon(onPressed: widget.toPeople, icon: const Icon(Icons.person_add_rounded), label: const Text('کس ورزیات کړئ')),
                  ],
                ),
              ),
            ];
          }
          return [
            for (final p in some) ...[
              Panel(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    _Face(p),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: t.titleMedium),
                        Text('${p.waiting.clips} ټوټې · ${howLong(p.waiting.hours)} · ${whenWas(p.last)}', style: t.bodySmall),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Conditions(p.waiting),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                        onPressed: () => open(JudgePage(p)),
                        icon: const Icon(Icons.hearing_rounded),
                        label: const Text('واورئ او وګورئ'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(tooltip: 'ټولې ومنئ', onPressed: () => _all(p, true), icon: const Icon(Icons.done_all_rounded, color: AppColors.ok)),
                    IconButton(tooltip: 'ټولې رد کړئ', onPressed: () => _all(p, false), icon: const Icon(Icons.close_rounded, color: AppColors.live)),
                  ]),
                ]),
              ),
              const SizedBox(height: 10),
            ],
          ];
        },
      );
}

/// Everybody who was invited.
class PeopleView extends StatefulWidget {
  const PeopleView({super.key});

  @override
  State<PeopleView> createState() => _PeopleViewState();
}

class _PeopleViewState extends State<PeopleView> with _Asks<PeopleView, List<Person>> {
  @override
  Future<List<Person>> ask() => teacher.room.people();

  Future<void> _add() async {
    final name = await showGlassDialog<String>(context: context, builder: (_) => const _NameDialog());
    if (name == null || name.trim().isEmpty || !mounted) return;
    ({String id, String invite})? made;
    if (!await attempt(context, () async => made = await teacher.room.addPerson(name)) || !mounted) return;
    await load();
    final p = value?.where((p) => p.id == made?.id).firstOrNull;
    if (p != null && mounted) await open(PersonPage(p));
  }

  @override
  Widget build(BuildContext context) => Loaded<List<Person>>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, all) {
          final t = Theme.of(context).textTheme;
          return [
            BigButton('کس ورزیات کړئ', 'یو نوم ولیکئ، بیا ورته بلنه ولېږئ', Icons.person_add_rounded, filled: true, onTap: _add),
            const SizedBox(height: 12),
            for (final p in all) ...[
              Panel(
                clip: true,
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 4),
                  leading: Opacity(opacity: p.on ? 1 : 0.4, child: _Face(p)),
                  title: Text(p.invite == null ? '${p.name} (تاسو)' : p.name, style: t.titleSmall),
                  subtitle: Text(!p.on ? 'بند دی' : [if (p.yes.clips > 0) 'منل شوي ${howLong(p.yes.hours)}', whenWas(p.last)].join(' · '), style: t.bodySmall),
                  trailing: p.waiting.clips > 0 ? Tag('${p.waiting.clips} په تمه', color: AppColors.warn) : const Icon(Icons.chevron_right_rounded),
                  onTap: () => open(PersonPage(p)),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ];
        },
      );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('د کس نوم'),
        content: TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'لکه: احمد'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('نه')),
          FilledButton(onPressed: () => Navigator.pop(context, _name.text), child: const Text('زیات یې کړئ')),
        ],
      );
}

/// What somebody gets by message, ready to follow.
String invitation(String name, String code) => 'سلام $name!\n'
    'راځئ سمّاع ته زموږ ژبه ور زده کړو.\n'
    '۱. د «$appName» اپ پرانیزئ.\n'
    '۲. لاندې «ښوونه» ټک کړئ.\n'
    '۳. دا بلنه پکې ولیکئ:\n'
    '$code';

/// One person: the invitation, all they did, and what they may.
class PersonPage extends StatefulWidget {
  const PersonPage(this.person, {super.key});
  final Person person;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final Teacher _teacher = AppScope.of(context).teacher;
  late Person _p = widget.person;
  late bool _on = _p.on;
  late String? _invite = _p.invite;

  Future<void> _load() async {
    final all = await _teacher.room.people();
    final p = all.where((p) => p.id == _p.id).firstOrNull;
    if (p != null && mounted) setState(() => _p = p);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await attempt(context, _load);
  }

  Future<void> _switch(bool on) async {
    setState(() => _on = on);
    if (!await attempt(context, () => _teacher.room.changePerson(_p.id, on: on)) && mounted) setState(() => _on = !on);
  }

  Future<void> _newCode() async {
    if (!await sure(context, 'نوې بلنه جوړه کړئ؟', 'پخوانۍ بلنه به نوره کار نه کوي. ${_p.name} ته به نوې لېږئ.', 'نوې یې جوړه کړئ') || !mounted) return;
    String? code;
    if (await attempt(context, () async => code = await _teacher.room.changePerson(_p.id, newCode: true)) && mounted) setState(() => _invite = code);
  }

  Future<void> _forget() async {
    if (!await sure(context, '${_p.name} لرې کړئ؟', 'د ${_p.name} ټول غږونه او متنونه به هم د تل لپاره پاک شي، منل شوي هم.', 'ټول پاک کړئ') || !mounted) return;
    if (await attempt(context, () => _teacher.room.forgetPerson(_p.id)) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final invite = _invite;
    return Scaffold(
      appBar: AppBar(title: Text(_p.name)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 20), children: [
              if (invite != null) ...[
                Card2(title: 'بلنه', icon: Icons.mail_outline_rounded, children: [
                  Text('دا ${_p.name} ته ولېږئ. بل چا ته یې مه ورکوئ.', style: t.bodySmall),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SelectableText(invite,
                        maxLines: 1,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontFamily: 'Manrope', fontSize: 17, height: 1.6, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => launchUrl(Uri.https('wa.me', '/', {'text': invitation(_p.name, invite)}), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.send_rounded),
                        label: const Text('په واټساپ کې'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: invitation(_p.name, invite)));
                          if (context.mounted) toast(context, 'بلنه کاپي شوه. اوس یې هر چېرته پېسټ کړئ.');
                        },
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('کاپي'),
                      ),
                    ),
                  ]),
                ]),
                const SizedBox(height: 10),
              ],
              Card2(title: 'کار یې', icon: Icons.bar_chart_rounded, children: [
                Text('ټول ${howLong(_p.hours)} · وروستی ځل: ${whenWas(_p.last)}', style: t.bodySmall),
                const SizedBox(height: 10),
                Counts(
                  waiting: _p.waiting,
                  yes: _p.yes,
                  no: _p.no,
                  onTap: (state, title) => _open(state == 'waiting' ? JudgePage(_p) : PiecesPage(title, state, who: _p.id)),
                ),
                if (_p.yes.clips > 0) ...[
                  const SizedBox(height: 14),
                  Text('منل شوي غږونه یې:', style: t.labelMedium),
                  const SizedBox(height: 6),
                  Conditions(_p.yes),
                ],
              ]),
              if (invite != null) ...[
                const SizedBox(height: 10),
                Panel(
                  clip: true,
                  child: Column(children: [
                    SwitchListTile(
                      title: const Text('کار کولای شي'),
                      subtitle: const Text('بند یې کړئ، نو بیا څه نه شي لېږلای. کار یې پاتې کېږي.'),
                      value: _on,
                      onChanged: _switch,
                    ),
                    ListTile(
                      leading: const Icon(Icons.key_rounded),
                      title: const Text('نوې بلنه'),
                      subtitle: const Text('که پخوانۍ بلنه د بل چا لاس ته ورغلې وي'),
                      onTap: _newCode,
                    ),
                    ListTile(
                      leading: const Icon(Icons.person_remove_rounded, color: AppColors.live),
                      title: const Text('لرې یې کړئ'),
                      subtitle: const Text('کس او ټول غږونه یې پاکېږي'),
                      onTap: _forget,
                    ),
                  ]),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// From accepted hours to a training on Kaggle, and what came of it.
class TrainingView extends StatefulWidget {
  const TrainingView({super.key});

  @override
  State<TrainingView> createState() => _TrainingViewState();
}

class _TrainingViewState extends State<TrainingView> with _Asks<TrainingView, Training> {
  /// People whose work stays out this time.
  final _out = <String>{};
  bool _busy = false;

  @override
  Future<Training> ask() => teacher.room.training();

  Future<void> _do(Future<void> Function() work) async {
    setState(() => _busy = true);
    await attempt(context, work);
    await load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _order(Training v, double hours, List<String> who) async {
    final little = hours < v.goal;
    if (little &&
        !await sure(context, 'اوس یې پیلوئ؟', 'لا ${howLong(hours)} نوی غږ لرئ. هره روزنه د کېګل شاوخوا ۱۱ ساعته لګوي، نو ښه به وي چې ${v.goal.round()} ساعتو ته ورسېږي.',
            'بیا هم یې چمتو کړئ', danger: false)) {
      return;
    }
    if (mounted) await _do(() => teacher.room.order(who));
  }

  @override
  Widget build(BuildContext context) => Loaded<Training>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, v) {
          final run = v.running;
          final past = [for (final o in v.orders) if (o != run) o];
          return [
            if (run != null) ...[_Running(run, busy: _busy, cancel: () async {
              if (await sure(context, 'دا روزنه لغوه کړئ؟', 'منل شوي غږونه پاتې کېږي؛ بیا یې چمتو کولای شئ.', 'لغوه یې کړئ') && mounted) {
                await _do(teacher.room.cancelOrder);
              }
            })] else _fresh(context, v),
            if (run == null && v.busy != null) Padding(padding: const EdgeInsets.only(top: 10), child: _Note('کېګل اوس موډل روزي (${v.busy}). نوې روزنه یې تر پای وروسته پیل کړئ.')),
            for (final o in past) ...[const SizedBox(height: 10), _Past(o)],
          ];
        },
      );

  Widget _fresh(BuildContext context, Training v) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final who = [for (final p in v.people) if (!_out.contains(p.id)) p];
    final hours = who.fold(0.0, (a, p) => a + p.told.hours);
    final part = v.goal == 0 ? 0.0 : (hours / v.goal).clamp(0.0, 1.0);
    return Card2(title: 'راتلونکې روزنه', icon: Icons.model_training_rounded, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(hours == 0 ? '0' : howLong(hours), style: TextStyle(fontSize: 28, height: 1.3, fontWeight: FontWeight.w900, color: scheme.primary)),
        const SizedBox(width: 8),
        Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 5), child: Text('له ${v.goal.round()} ساعتونو چمتو دي', style: t.bodyMedium))),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: LinearProgressIndicator(value: part, minHeight: 12, color: part >= 1 ? AppColors.ok : scheme.primary, backgroundColor: Palette.of(context).sunken),
      ),
      const SizedBox(height: 12),
      if (v.people.isEmpty)
        Text(
          v.waiting > 0 ? 'لا څه نه دي منل شوي. ${v.waiting} ټوټې په «کتنه» کې ستاسو لاره ګوري.' : 'دلته یوازې هغه غږونه راځي چې تاسو په «کتنه» کې منلي وي.',
          style: t.bodyMedium?.copyWith(height: 1.7),
        )
      else ...[
        Text('د چا کار پکې شامل شي؟', style: t.titleSmall),
        for (final p in v.people)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: !_out.contains(p.id),
            onChanged: (on) => setState(() => on! ? _out.remove(p.id) : _out.add(p.id)),
            title: Text(p.name),
            subtitle: Text('${p.told.clips} ټوټې · ${howLong(p.told.hours)}', style: t.bodySmall),
          ),
        const SizedBox(height: 6),
        Conditions(v.fresh),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('order'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: _busy || who.isEmpty ? null : () => _order(v, hours, [for (final p in who) p.id]),
          icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.playlist_add_check_rounded),
          label: const Text('روزنه چمتو کړئ'),
        ),
      ],
      if (v.learnt > 0) ...[const SizedBox(height: 10), Text('سمّاع تر اوسه ستاسو له ښوونکو ${howLong(v.learnt)} زده کړي دي.', style: t.bodySmall)],
    ]);
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.warn),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.7))),
        ]),
      );
}

/// The order that waits for Kaggle, or is there.
class _Running extends StatelessWidget {
  const _Running(this.o, {required this.cancel, required this.busy});
  final Order o;
  final VoidCallback cancel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final settings = AppScope.of(context).settings;
    final what = '${o.clips} ټوټې · ${howLong(o.hours)} · ${o.people.join('، ')}';
    if (o.state == 'training') {
      return Card2(title: 'روزنه روانه ده', icon: Icons.model_training_rounded, children: [
        const LinearProgressIndicator(minHeight: 8, borderRadius: BorderRadius.all(Radius.circular(9))),
        const SizedBox(height: 12),
        Text(what, style: t.bodyMedium),
        Text('پیل: ${whenWas(o.started)}. شاوخوا ۱۱ ساعته وخت نیسي. پایله به همدلته راشي؛ د دې پاڼې پرانیستل ته اړتیا نشته.', style: t.bodySmall?.copyWith(height: 1.8)),
      ]);
    }
    Widget step(String n, String title, String text, [Widget? more]) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.saffron.withValues(alpha: 0.25), shape: BoxShape.circle),
              child: Text(n, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, height: 1.2)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: t.titleSmall),
                Text(text, style: t.bodySmall?.copyWith(height: 1.8)),
                if (more != null) ...[const SizedBox(height: 8), more],
              ]),
            ),
          ]),
        );
    return Card2(title: o.state == 'stopped' ? 'روزنه نیمایي کې ودرېده' : 'روزنه چمتو ده. اوس یې پیل کړئ', icon: Icons.playlist_add_check_rounded, children: [
      Text(what, style: t.bodyMedium),
      const SizedBox(height: 14),
      ValueListenableBuilder<String>(
        valueListenable: settings.teachNotebook,
        builder: (context, link, _) => step(
          '۱',
          'کېګل پرانیزئ',
          link.isEmpty ? 'د سمّاع د روزنې نوټبوک پرانیزئ (GPU).' : 'ستاسو د روزنې نوټبوک پرانیستل کېږي.',
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => launchUrl(Uri.parse(link.isEmpty ? 'https://www.kaggle.com/work/code' : link), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('کېګل پرانیزئ'),
              ),
            ),
            IconButton(
              tooltip: 'د نوټبوک لینک',
              onPressed: () async {
                final v = await showGlassDialog<String>(context: context, builder: (_) => _LinkDialog(link));
                if (v != null) settings.teachNotebook.value = v.trim();
              },
              icon: const Icon(Icons.link_rounded),
            ),
          ]),
        ),
      ),
      step('۲', 'Save Version ټک کړئ', 'بیا «Save & Run All» وټاکئ، او Save ټک کړئ.'),
      step('۳', 'بس، نور کار نشته', 'پاڼه بندولای شئ. منل شوي غږونه پخپله ور ځي، او پایله همدلته ښکاري.'),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(onPressed: busy ? null : cancel, icon: const Icon(Icons.undo_rounded), label: const Text('لغوه یې کړئ')),
      ),
    ]);
  }
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog(this.link);
  final String link;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  late final _c = TextEditingController(text: widget.link);
  String? _wrong;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _keep() {
    final v = _c.text.trim();
    final u = Uri.tryParse(v);
    if (v.isNotEmpty && (u == null || u.scheme != 'https' || !(u.host == 'kaggle.com' || u.host.endsWith('.kaggle.com')))) {
      return setState(() => _wrong = 'د کېګل لینک نه دی.');
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('د نوټبوک لینک'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('په کېګل کې خپل د GPU نوټبوک پرانیزئ، پته یې کاپي او دلته یې کېږدئ. بیا به تڼۍ مخامخ هغه پرانیزي.', style: TextStyle(height: 1.7)),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: 'https://www.kaggle.com/code/…', errorText: _wrong),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('نه')),
          FilledButton(onPressed: _keep, child: const Text('خوندي یې کړئ')),
        ],
      );
}

/// A training that is over: wrong words in a hundred, before and after.
class _Past extends StatelessWidget {
  const _Past(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = o.made;
    return Card2(
      title: o.better ? 'سمّاع ښه شو' : 'سمّاع پر خپل ځای پاتې شو',
      icon: o.better ? Icons.thumb_up_rounded : Icons.pause_circle_outline_rounded,
      trailing: Text('${d.year}-${d.month}-${d.day}', style: t.labelSmall?.copyWith(fontFamily: 'Manrope')),
      children: [
        Text('${o.clips} ټوټې · ${howLong(o.hours)} · ${o.people.join('، ')}', style: t.bodySmall),
        if (!o.better) Text('نوی موډل تر پخواني ښه نه و، نو پخوانی وساتل شو. غږونه پاتې دي او په راتلونکې روزنه کې هم شاملېږي.', style: t.bodySmall?.copyWith(height: 1.7)),
        const SizedBox(height: 10),
        Text('په سلو کلمو کې غلطې (څومره چې لږې وي، ښه دي):', style: t.labelMedium),
        for (final e in teachLangs.entries)
          if (o.before[e.key] case final a?)
            if (o.after[e.key] case final b?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: Text(e.value, style: t.bodyMedium)),
                  Text('$a', style: t.bodyMedium?.copyWith(fontFamily: 'Manrope')),
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward_rounded, size: 16)),
                  Text('$b',
                      style: t.bodyMedium?.copyWith(
                          fontFamily: 'Manrope', fontWeight: FontWeight.w800, color: b < a ? AppColors.ok : (b > a + 0.5 ? AppColors.live : null))),
                ]),
              ),
      ],
    );
  }
}
