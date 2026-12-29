import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'kit.dart';
import 'look.dart';
import 'scope.dart';
import 'words.dart';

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

  @override
  Future<Training> ask() => _teacher.room.training();

  Future<void> _do(Future<void> Function() work) async {
    setState(() => _busy = true);
    await attempt(context, work);
    await load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _order(Training v, double hours, List<String> who) async {
    if (hours < v.goal &&
        !await sure(context, 'اوس یې چمتو کړئ؟', 'لا ${howLong(hours)} نوی غږ لرئ. هره روزنه د کېګل شاوخوا ۱۱ ساعته لګوي، نو ښه به وي چې ${digits(v.goal.round())} ساعتو ته ورسېږي.',
            'بیا هم یې چمتو کړئ', danger: false)) {
      return;
    }
    if (mounted) await _do(() => _teacher.room.order(who));
  }

  Future<void> _cancel() async {
    if (await sure(context, 'دا روزنه لغوه کړئ؟', 'منل شوي غږونه پاتې کېږي؛ بیا یې چمتو کولای شئ.', 'لغوه یې کړئ') && mounted) await _do(_teacher.room.cancelOrder);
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
            if (run == null) _next(context, v) else if (run.state == 'training') _Learning(run) else _Steps(run, busy: _busy, cancel: _cancel),
            if (run == null && v.busy != null) Notice('کېګل اوس موډل روزي (${v.busy}). نوې روزنه یې تر پای وروسته پیل کړئ.', good: true),
            if (past.isNotEmpty) const Heading('پخوانۍ روزنې'),
            for (final o in past) ...[_Report(o), const SizedBox(height: 10)],
          ];
        },
      );

  Widget _next(BuildContext context, Training v) {
    final c = Look.of(context);
    final who = [for (final p in v.people) if (!_out.contains(p.id)) p];
    final hours = who.fold(0.0, (a, p) => a + p.told.hours);
    final part = v.goal == 0 ? 0.0 : (hours / v.goal).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Leaf(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('د راتلونکې روزنې لپاره', style: Look.title(15.5, color: c.dim)),
          Text(hours == 0 ? 'لا هېڅ نه دي چمتو' : '${howLong(hours)} چمتو دي', style: Look.title(24, color: c.ink, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          Measure(part, tall: 16, color: part >= 1 ? c.yes : null),
          const SizedBox(height: 6),
          Text(part >= 1 ? 'بس دي. روزنه پیلولای شئ.' : 'ښه روزنه لږ تر لږه ${digits(v.goal.round())} ساعته غواړي.', style: Look.text(16, color: c.dim)),
          if (v.people.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              v.waiting > 0 ? '${digits(v.waiting)} ټوټې په «کتنه» کې ستاسو پرېکړې ته په تمه دي.' : 'دلته یوازې هغه غږونه راځي چې تاسو په «کتنه» کې منلي وي.',
              style: Look.text(16.5, color: c.ink),
            ),
          ],
        ]),
      ),
      if (v.people.isNotEmpty) ...[
        const Heading('د چا کار پکې شامل شي؟'),
        Leaf(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, p) in v.people.indexed) ...[
              if (i > 0) Divider(height: 1.5, thickness: 1.5, color: c.line),
              CheckboxListTile(
                controlAffinity: ListTileControlAffinity.leading,
                value: !_out.contains(p.id),
                onChanged: (on) => setState(() => on! ? _out.remove(p.id) : _out.add(p.id)),
                title: Text(p.name, style: Look.title(15.5, color: c.ink)),
                secondary: Text('${digits(p.told.clips)} ټوټې · ${howLong(p.told.hours)}', style: Look.text(15.5, color: c.dim)),
              ),
            ],
          ]),
        ),
        const Heading('دا غږونه څنګه دي؟'),
        Conditions(v.fresh),
        const SizedBox(height: 20),
        KeyButton('روزنه چمتو کړئ',
            key: const Key('order'), icon: Icons.school_rounded, tall: 56, busy: _busy, onPressed: who.isEmpty ? null : () => _order(v, hours, [for (final p in who) p.id])),
      ],
    ]);
  }
}

String _what(Order o) => '${digits(o.clips)} ټوټې · ${howLong(o.hours)} · ${o.people.join('، ')}';

/// The model learns now.
class _Learning extends StatelessWidget {
  const _Learning(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Leaf(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('سمّاع همدا اوس زده کړه کوي', style: Look.title(19, color: c.ink)),
        const SizedBox(height: 12),
        const Measure(null, tall: 10),
        const SizedBox(height: 12),
        Text(_what(o), style: Look.text(16.5, color: c.ink)),
        Text('پیل: ${whenWas(o.started)}. شاوخوا ۱۱ ساعته وخت نیسي. پایله به همدلته راشي؛ دا پاڼه بندولای شئ.', style: Look.text(16, color: c.dim)),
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
    final c = Look.of(context);
    final keep = Scope.of(context).teacher.keep;
    Widget step(String n, String title, String text, [Widget? more]) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Look.board, borderRadius: BorderRadius.circular(7)),
              child: Text(n, style: Look.title(17, color: Look.chalk, height: 1.4)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: Look.title(16.5, color: c.ink)),
                Text(text, style: Look.text(16, color: c.dim)),
                if (more != null) ...[const SizedBox(height: 10), more],
              ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Leaf(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(o.state == 'stopped' ? 'روزنه نیمایي کې ودرېده. بیا یې پیل کړئ.' : 'روزنه چمتو ده. اوس یې پیل کړئ.', style: Look.title(19, color: c.ink)),
          Text(_what(o), style: Look.text(16, color: c.dim)),
          ValueListenableBuilder<String>(
            valueListenable: keep.notebook,
            builder: (context, link, _) => step(
              '۱',
              'کېګل پرانیزئ',
              link.isEmpty ? 'هلته د سمّاع د روزنې نوټبوک پرانیزئ (GPU).' : 'ستاسو د روزنې نوټبوک پرانیستل کېږي.',
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                KeyButton('کېګل پرانیزئ',
                    icon: Icons.open_in_new_rounded,
                    onPressed: () => launchUrl(Uri.parse(link.isEmpty ? 'https://www.kaggle.com/work/code' : link), mode: LaunchMode.externalApplication)),
                TextButton(
                  onPressed: () async {
                    final v = await showDialog<String>(context: context, builder: (_) => _LinkDialog(link));
                    if (v != null) keep.notebook.value = v.trim();
                  },
                  child: Text(link.isEmpty ? 'د خپل نوټبوک لینک وساتئ' : 'د نوټبوک لینک بدل کړئ'),
                ),
              ]),
            ),
          ),
          step('۲', 'Save Version ټک کړئ', 'بیا «Save & Run All» وټاکئ، او Save ټک کړئ.'),
          step('۳', 'بس، نور کار نشته', 'منل شوي غږونه پخپله ور ځي، او پایله همدلته ښکاري.'),
        ]),
      ),
      const SizedBox(height: 6),
      TextButton(style: TextButton.styleFrom(foregroundColor: c.no), onPressed: busy ? null : cancel, child: const Text('دا روزنه لغوه کړئ')),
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
      return setState(() => _wrong = 'دا د کېګل لینک نه دی.');
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('د نوټبوک لینک'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('په کېګل کې خپل د GPU نوټبوک پرانیزئ، پته یې کاپي او دلته یې کېږدئ. بیا به تڼۍ مخامخ هغه پرانیزي.'),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: 'https://www.kaggle.com/code/…', hintTextDirection: TextDirection.ltr, errorText: _wrong),
          ),
        ]),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(children: [
            Expanded(child: KeyButton('نه', kind: KeyKind.plain, onPressed: () => Navigator.pop(context))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: KeyButton('وساتئ', onPressed: _keep)),
          ]),
        ],
      );
}

/// A training that is over: wrong words in a hundred, before and after.
class _Report extends StatelessWidget {
  const _Report(this.o);
  final Order o;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final d = o.made;
    TableRow row(String a, String b, String e, {bool head = false, Color? last}) {
      Widget cell(String s, {Color? color, bool end = true}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(s, textAlign: end ? TextAlign.end : TextAlign.start, style: head ? Look.text(15, color: c.dim) : Look.title(15.5, color: color ?? c.ink)),
          );
      return TableRow(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: 1.2))),
        children: [cell(a, end: false), cell(b), cell(e, color: last)],
      );
    }

    return Leaf(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(o.better ? Icons.check_circle_rounded : Icons.pause_circle_rounded, color: o.better ? c.yes : c.wait, size: 26),
          const SizedBox(width: 10),
          Expanded(child: Text(o.better ? 'سمّاع ښه شو' : 'سمّاع پر خپل ځای پاتې شو', style: Look.title(17, color: c.ink))),
          Text(digits('${d.year}/${d.month}/${d.day}'), style: Look.text(15, color: c.dim)),
        ]),
        Text(_what(o), style: Look.text(15.5, color: c.dim)),
        if (!o.better) Text('نوی موډل تر پخواني ښه نه و، نو پخوانی وساتل شو. دا غږونه په راتلونکې روزنه کې بیا شاملېږي.', style: Look.text(16, color: c.ink)),
        const SizedBox(height: 10),
        Table(columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(), 2: FlexColumnWidth()}, children: [
          row('په سلو کلمو کې غلطې', 'مخکې', 'وروسته', head: true),
          for (final e in languages.entries)
            if (o.before[e.key] case final a?)
              if (o.after[e.key] case final b?) row(e.value, howMany(a), howMany(b), last: b < a ? c.yes : (b > a + 0.5 ? c.no : null)),
        ]),
      ]),
    );
  }
}
