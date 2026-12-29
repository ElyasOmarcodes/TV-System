import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/class_room.dart';
import '../core/keep.dart';
import '../core/teacher.dart';
import 'charts.dart';
import 'kit.dart';
import 'look.dart';
import 'motion.dart';
import 'review.dart';
import 'scope.dart';
import 'words.dart';

/// The page of one's own notebook, or null.
Future<void> askNotebook(BuildContext context, Keep keep) async {
  final v = await write(
    context,
    icon: Icons.link_rounded,
    tone: Tone.sky,
    title: 'د نوټبوک لینک',
    text: 'په کېګل کې خپل د GPU نوټبوک پرانیزئ، پته یې کاپي او دلته یې کېږدئ. بیا به تڼۍ مخامخ هغه پرانیزي.',
    hint: 'https://www.kaggle.com/code/…',
    start: keep.notebook.value,
    way: TextDirection.ltr,
    yes: 'وساتئ',
    wrong: (v) {
      final u = Uri.tryParse(v.trim());
      return v.trim().isNotEmpty && (u == null || u.scheme != 'https' || !(u.host == 'kaggle.com' || u.host.endsWith('.kaggle.com'))) ? 'دا د کېګل لینک نه دی.' : null;
    },
  );
  if (v != null) keep.notebook.value = v.trim();
}

/// From accepted hours to a training on Kaggle, and what came of it.
class TrainingBody extends StatefulWidget {
  const TrainingBody({super.key});

  @override
  State<TrainingBody> createState() => _TrainingBodyState();
}

class _TrainingBodyState extends State<TrainingBody> with Asks<TrainingBody, Training> {
  late final Teacher _teacher = Scope.of(context).teacher;

  /// People whose work stays out this time.
  final _out = <String>{};
  bool _busy = false;
  String _lang = 'ps';

  @override
  Future<Training> fetch() => _teacher.room.training();

  Future<void> _do(Future<void> Function() work) async {
    setState(() => _busy = true);
    await attempt(context, work);
    await load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _order(Training v, double hours, List<String> who) async {
    if (hours < v.goal &&
        !await sure(context, 'اوس یې چمتو کړئ؟',
            'لا ${howLong(hours)} نوی غږ لرئ. هره روزنه د کېګل شاوخوا ۱۱ ساعته لګوي، نو ښه به وي چې ${digits(v.goal.round())} ساعتو ته ورسېږي.', 'بیا هم یې چمتو کړئ',
            danger: false)) {
      return;
    }
    if (mounted) await _do(() => _teacher.room.order(who));
  }

  Future<void> _cancel() async {
    if (await sure(context, 'دا روزنه لغوه کړئ؟', 'منل شوي غږونه پاتې کېږي؛ بیا یې چمتو کولای شئ.', 'لغوه یې کړئ') && mounted) await _do(_teacher.room.cancelOrder);
  }

  Future<void> _goal(double now) async {
    var v = now;
    final got = await choose<double>(
      context,
      title: 'څو ساعته بس دي؟',
      text: 'چې دومره نوي غږونه ومنل شي، روزنه د پیل لپاره چمتو ده.',
      of: (context) => [
        StatefulBuilder(
          builder: (context, again) => Column(children: [
            Text('${digits(v.round())} ساعته', style: Look.of(context).huge),
            Slider(value: v.clamp(1, 50), min: 1, max: 50, divisions: 49, onChanged: (x) => again(() => v = x)),
          ]),
        ),
        Cta('وساتئ', icon: Icons.check_rounded, onTap: () => Navigator.pop(context, v)),
      ],
    );
    if (got != null && mounted) await _do(() => _teacher.room.setRules(goal: got.roundToDouble()));
  }

  @override
  Widget build(BuildContext context) => Loaded<Training>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, v) {
          final run = v.running, past = [for (final o in v.orders) if (o != run) o];
          final done = [for (final o in past.reversed) if (o.after[_lang] != null) o];
          return [
            if (run == null) ..._next(context, v) else if (run.state == 'training') _Learning(run) else _Steps(run, busy: _busy, cancel: _cancel),
            if (run == null && v.busy != null)
              Padding(padding: const EdgeInsets.only(top: 14), child: Notice('کېګل اوس موډل روزي (${v.busy}). نوې روزنه یې تر پای وروسته پیل کړئ.', tone: Tone.sky)),
            if (past.isNotEmpty) ...[
              const Part('سمّاع څومره پرمختګ کړی؟'),
              Leaf(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Pick<String>(value: _lang, of: tongues(), onPick: (x) => setState(() => _lang = x)),
                  const SizedBox(height: 16),
                  if (done.isEmpty)
                    Text('د دې ژبې شمېرې لا نشته.', style: Look.of(context).body)
                  else
                    Way([if (done.first.before[_lang] case final b?) (done.first.made, b), for (final o in done) (o.ended ?? o.made, o.after[_lang]!)], color: Look.of(context).tongue(_lang)),
                  const SizedBox(height: 6),
                  Text('هر څومره چې کرښه ښکته ځي، سمّاع لږ غلطي کوي.', style: Look.of(context).small),
                ]),
              ),
              const Part('پخوانۍ روزنې'),
            ],
            for (final o in past) Padding(padding: const EdgeInsets.only(bottom: 12), child: _Report(o)),
          ];
        },
      );

  List<Widget> _next(BuildContext context, Training v) {
    final l = Look.of(context);
    final who = [for (final p in v.people) if (!_out.contains(p.id)) p];
    final hours = who.fold(0.0, (a, p) => a + p.told.hours);
    final part = v.goal == 0 ? 0.0 : (hours / v.goal).clamp(0.0, 1.0);
    return [
      Leaf(
        pad: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(children: [
          Ring(
            part,
            size: 176,
            thick: 17,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(howLong(hours), style: l.huge.copyWith(fontSize: 24)),
              Text('له ${digits(v.goal.round())} ساعتو', style: l.small),
            ]),
          ),
          const SizedBox(height: 14),
          Text(part >= 1 ? 'بس دي! روزنه پیلولای شئ.' : (hours == 0 ? 'لا هېڅ منل شوی غږ نه دی چمتو' : 'لا ${howLong(v.goal - hours)} پکار دي'), textAlign: TextAlign.center, style: l.head),
          Text(
            v.people.isEmpty && v.waiting > 0
                ? '${digits(v.waiting)} ټوټې په «کتنه» کې ستاسو پرېکړې ته په تمه دي.'
                : 'دلته هغه غږونه راټولېږي چې تاسو منلي وي او لا نه دي روزل شوي.',
            textAlign: TextAlign.center,
            style: l.body.copyWith(color: l.dim),
          ),
          if (_teacher.can('class')) TextButton.icon(onPressed: () => _goal(v.goal), icon: const Icon(Icons.tune_rounded), label: const Text('هدف بدل کړئ')),
        ]),
      ),
      if (v.people.isNotEmpty) ...[
        const Part('د چا کار پکې شامل شي؟'),
        Rows([
          for (final p in v.people)
            InkWell(
              onTap: () => setState(() => _out.contains(p.id) ? _out.remove(p.id) : _out.add(p.id)),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
                child: Row(children: [
                  Face(p.name, size: 42, on: !_out.contains(p.id)),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: l.title),
                      Text('${digits(p.told.clips)} ټوټې · ${howLong(p.told.hours)}', style: l.small),
                    ]),
                  ),
                  Checkbox(value: !_out.contains(p.id), onChanged: (on) => setState(() => on! ? _out.remove(p.id) : _out.add(p.id))),
                ]),
              ),
            ),
        ]),
        const Part('دا غږونه څنګه دي؟'),
        Leaf(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (v.fresh.langs.isNotEmpty) ...[Shares.tongues(l, v.fresh), const SizedBox(height: 14)],
            Conditions(v.fresh),
          ]),
        ),
        const SizedBox(height: 20),
        Cta('روزنه چمتو کړئ', key: const Key('order'), icon: Icons.rocket_launch_rounded, tall: 60, busy: _busy, onTap: who.isEmpty ? null : () => _order(v, hours, [for (final p in who) p.id])),
      ],
    ];
  }
}

String _what(Order o) => '${digits(o.clips)} ټوټې · ${howLong(o.hours)} · ${o.people.join('، ')}';

/// The model learns now.
class _Learning extends StatelessWidget {
  const _Learning(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    final gone = o.started == null ? 0.0 : DateTime.now().difference(o.started!).inMinutes / 60;
    return Leaf(
      pad: const EdgeInsets.fromLTRB(20, 16, 20, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Orb(size: 190, level: 0.35, colors: l.accent.silk.sublist(1), child: const Icon(Icons.school_rounded, size: 56, color: Colors.white))),
        Text('سمّاع همدا اوس زده کړه کوي', textAlign: TextAlign.center, style: l.head),
        const SizedBox(height: 14),
        Meter((gone / 11).clamp(0.02, 0.98), tall: 12),
        const SizedBox(height: 8),
        Text('${howMany(gone)} له شاوخوا ۱۱ ساعتو', textAlign: TextAlign.center, style: l.label),
        const SizedBox(height: 12),
        Text(_what(o), textAlign: TextAlign.center, style: l.body),
        Text('پایله به همدلته راشي؛ دا پاڼه بندولای شئ.', textAlign: TextAlign.center, style: l.small),
      ]),
    );
  }
}

/// What the owner does on Kaggle, step by step.
class _Steps extends StatelessWidget {
  const _Steps(this.o, {required this.cancel, required this.busy});
  final Order o;
  final VoidCallback cancel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), keep = Scope.of(context).teacher.keep;
    Widget step(int n, Tone tone, String title, String text, {Widget? more, bool last = false}) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Column(children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: ShapeDecoration(gradient: tone.sweep, shape: Look.round(16)),
                child: Text(digits(n), textScaler: TextScaler.noScaling, style: l.head.copyWith(color: tone.on, height: 1.3)),
              ),
              if (!last) Expanded(child: Container(width: 3, margin: const EdgeInsets.symmetric(vertical: 6), decoration: BoxDecoration(color: l.line, borderRadius: BorderRadius.circular(3)))),
            ]),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 20, top: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(title, style: l.title),
                  Text(text, style: l.body.copyWith(color: l.dim)),
                  if (more != null) ...[const SizedBox(height: 12), more],
                ]),
              ),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Leaf(
        pad: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(o.state == 'stopped' ? 'روزنه نیمایي کې ودرېده. بیا یې پیل کړئ.' : 'روزنه چمتو ده. اوس یې پیل کړئ.', style: l.head),
          Text(_what(o), style: l.small.copyWith(fontSize: 14.5)),
          const SizedBox(height: 20),
          ValueListenableBuilder<String>(
            valueListenable: keep.notebook,
            builder: (context, link, _) => step(
              1,
              Tone.sky,
              'کېګل پرانیزئ',
              link.isEmpty ? 'هلته د سمّاع د روزنې نوټبوک پرانیزئ (GPU).' : 'ستاسو د روزنې نوټبوک پرانیستل کېږي.',
              more: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Cta('کېګل پرانیزئ',
                    icon: Icons.open_in_new_rounded, tone: Tone.sky, onTap: () => launchUrl(Uri.parse(link.isEmpty ? 'https://www.kaggle.com/work/code' : link), mode: LaunchMode.externalApplication)),
                TextButton(onPressed: () => askNotebook(context, keep), child: Text(link.isEmpty ? 'د خپل نوټبوک لینک وساتئ' : 'د نوټبوک لینک بدل کړئ')),
              ]),
            ),
          ),
          step(2, Tone.violet, 'Save Version ټک کړئ', 'بیا «Save & Run All» وټاکئ، او Save ټک کړئ.'),
          step(3, Tone.leaf, 'بس، نور کار نشته', 'منل شوي غږونه پخپله ور ځي، او پایله همدلته ښکاري.', last: true),
        ]),
      ),
      const SizedBox(height: 8),
      TextButton(style: TextButton.styleFrom(foregroundColor: l.no), onPressed: busy ? null : cancel, child: const Text('دا روزنه لغوه کړئ')),
    ]);
  }
}

/// A training that is over: wrong words in a hundred, before and after.
class _Report extends StatelessWidget {
  const _Report(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Leaf(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Gem(o.better ? Icons.trending_up_rounded : Icons.pause_rounded, o.better ? Tone.leaf : Tone.amber, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.better ? 'سمّاع ښه شو' : 'سمّاع پر خپل ځای پاتې شو', style: l.title),
              Text('${date(o.made)} · ${_what(o)}', style: l.small),
            ]),
          ),
        ]),
        if (!o.better)
          Padding(padding: const EdgeInsets.only(top: 10), child: Text('نوی موډل تر پخواني ښه نه و، نو پخوانی وساتل شو. دا غږونه په راتلونکې روزنه کې بیا شاملېږي.', style: l.body)),
        if (o.after.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('په سلو کلمو کې غلطې، مخکې او وروسته', style: l.small),
          const SizedBox(height: 6),
          for (final e in languages.entries)
            if (o.before[e.key] case final a?)
              if (o.after[e.key] case final b?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Expanded(child: Text(e.value, style: l.body)),
                    Text(howMany(a), style: l.body.copyWith(color: l.dim)),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward_rounded, size: 16, color: l.faint)),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 72),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(howMany(b), style: l.title),
                        const SizedBox(width: 4),
                        if ((b - a).abs() >= 0.1)
                          Icon(b < a ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 17, color: b < a ? l.yes : l.no, semanticLabel: b < a ? 'ښه شوی' : 'خراب شوی'),
                      ]),
                    ),
                  ]),
                ),
        ],
      ]),
    );
  }
}
