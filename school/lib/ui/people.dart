import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'clips.dart';
import 'kit.dart';
import 'look.dart';
import 'scope.dart';
import 'words.dart';

/// What waits for the owner's yes, person by person.
class ReviewBody extends StatefulWidget {
  const ReviewBody({super.key});

  @override
  State<ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends State<ReviewBody> with Asks<ReviewBody, List<Person>> {
  late final Teacher _teacher = Scope.of(context).teacher;

  @override
  Future<List<Person>> ask() => _teacher.room.people();

  Future<void> _hear(Person p) async {
    await openPage<void>(context, JudgePage(p));
    unawaited(_teacher.refresh());
    if (mounted) await load();
  }

  Future<void> _all(Person p, bool yes) async {
    final n = digits(p.waiting.clips);
    final ok = yes
        ? await sure(context, 'د ${p.name} ټولې $n ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي. ښه به وي چې لږ تر لږه څو یې واورئ.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'د ${p.name} ټولې $n ټوټې رد کړئ؟', '${p.name} به یې بیا سمولای شي.', 'ټولې رد کړئ');
    if (!ok || !mounted) return;
    if (await attempt(context, () => _teacher.room.judge(who: p.id, yes: yes))) {
      unawaited(_teacher.refresh());
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Loaded<List<Person>>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, all) {
          final c = Look.of(context);
          final some = [for (final p in all) if (p.waiting.clips > 0) p];
          if (some.isEmpty) return const [Nothing(Icons.inbox_rounded, 'اوس د کتلو څه نشته', text: 'چې کارکوونکي څه واستوي، دلته به یې واورئ، ومنئ یا رد کړئ.')];
          return [
            for (final p in some) ...[
              Leaf(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Initial(p.name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(p.name, style: Look.title(17, color: c.ink)),
                        Text('${digits(p.waiting.clips)} ټوټې · ${howLong(p.waiting.hours)} · ${whenWas(p.last)}', style: Look.text(15.5, color: c.dim)),
                      ]),
                    ),
                    PopupMenuButton<bool>(
                      tooltip: 'نور',
                      onSelected: (yes) => _all(p, yes),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: true, child: Text('ټولې ومنئ')),
                        PopupMenuItem(value: false, child: Text('ټولې رد کړئ')),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Conditions(p.waiting),
                  const SizedBox(height: 14),
                  KeyButton('واورئ او پرېکړه وکړئ', key: Key('hear-${p.id}'), icon: Icons.hearing_rounded, onPressed: () => _hear(p)),
                ]),
              ),
              const SizedBox(height: 12),
            ],
          ];
        },
      );
}

/// Everybody who was invited.
class PeopleBody extends StatefulWidget {
  const PeopleBody({super.key});

  @override
  State<PeopleBody> createState() => _PeopleBodyState();
}

class _PeopleBodyState extends State<PeopleBody> with Asks<PeopleBody, List<Person>> {
  late final Teacher _teacher = Scope.of(context).teacher;

  @override
  Future<List<Person>> ask() => _teacher.room.people();

  Future<void> _open(Person p) async {
    await openPage<void>(context, PersonPage(p));
    if (mounted) await load();
  }

  Future<void> _add() async {
    final name = await showDialog<String>(context: context, builder: (_) => const _NameDialog());
    if (name == null || name.trim().isEmpty || !mounted) return;
    ({String id, String invite})? made;
    if (!await attempt(context, () async => made = await _teacher.room.addPerson(name)) || !mounted) return;
    await load();
    final p = value?.where((p) => p.id == made?.id).firstOrNull;
    if (p != null && mounted) await _open(p);
  }

  @override
  Widget build(BuildContext context) => Loaded<List<Person>>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, all) {
          final c = Look.of(context);
          return [
            KeyButton('کس ورزیات کړئ', key: const Key('add-person'), icon: Icons.person_add_rounded, tall: 56, onPressed: _add),
            const SizedBox(height: 14),
            for (final p in all) ...[
              Leaf(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                onTap: () => _open(p),
                child: Row(children: [
                  Initial(p.name, on: p.on),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(p.invite == null ? '${p.name} (تاسو)' : p.name, style: Look.title(16, color: c.ink)),
                      Text(!p.on ? 'بند دی' : [if (p.yes.clips > 0) 'منل شوي ${howLong(p.yes.hours)}', whenWas(p.last)].join(' · '), style: Look.text(15.5, color: c.dim)),
                    ]),
                  ),
                  if (p.waiting.clips > 0) Stamp('${digits(p.waiting.clips)} په تمه', color: c.wait),
                  Icon(Icons.chevron_right_rounded, color: c.dim),
                ]),
              ),
              const SizedBox(height: 10),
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
        title: const Text('د کس نوم ولیکئ'),
        content: TextField(
          key: const Key('person-name'),
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'لکه: احمد'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(children: [
            Expanded(child: KeyButton('نه', kind: KeyKind.plain, onPressed: () => Navigator.pop(context))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: KeyButton('زیات یې کړئ', key: const Key('person-ok'), onPressed: () => Navigator.pop(context, _name.text))),
          ]),
        ],
      );
}

/// What somebody gets by message, ready to follow.
String invitation(String name, String code) => 'سلام $name!\n'
    'راځئ سمّاع ته زموږ ژبه ور زده کړو.\n'
    '۱. د «$programName» پروګرام پرانیزئ.\n'
    '۲. «زه بلل شوی یم» ټک کړئ.\n'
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
  late final Teacher _teacher = Scope.of(context).teacher;
  late Person _p = widget.person;
  late bool _on = _p.on;
  late String? _invite = _p.invite;

  Future<void> _load() async {
    final all = await _teacher.room.people();
    final p = all.where((p) => p.id == _p.id).firstOrNull;
    if (p != null && mounted) setState(() => _p = p);
  }

  Future<void> _open(Widget page) async {
    await openPage<void>(context, page);
    if (mounted) await attempt(context, _load);
  }

  Future<void> _switch(bool on) async {
    setState(() => _on = on);
    if (!await attempt(context, () => _teacher.room.changePerson(_p.id, on: on)) && mounted) setState(() => _on = !on);
  }

  Future<void> _newCode() async {
    if (!await sure(context, 'نوې بلنه جوړه کړئ؟', 'پخوانۍ بلنه به نوره کار نه کوي. ${_p.name} ته به نوې لېږئ.', 'نوې یې جوړه کړئ', danger: false) || !mounted) return;
    String? code;
    if (await attempt(context, () async => code = await _teacher.room.changePerson(_p.id, newCode: true)) && mounted) setState(() => _invite = code);
  }

  Future<void> _forget() async {
    if (!await sure(context, '${_p.name} لرې کړئ؟', 'د ${_p.name} ټول غږونه او متنونه به هم د تل لپاره پاک شي، منل شوي هم.', 'ټول پاک کړئ') || !mounted) return;
    if (await attempt(context, () => _teacher.room.forgetPerson(_p.id)) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final invite = _invite;
    Widget line(IconData icon, String title, String text, VoidCallback onTap, {Color? color}) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
            child: Row(children: [
              Icon(icon, size: 24, color: color ?? c.ink),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(title, style: Look.title(15.5, color: color ?? c.ink)),
                  Text(text, style: Look.text(15.5, color: c.dim, height: 1.5)),
                ]),
              ),
            ]),
          ),
        );
    return Sheet(
      _p.name,
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
        if (invite != null) ...[
          Leaf(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('د ${_p.name} بلنه', style: Look.title(16.5, color: c.ink)),
              Text('دا یوازې ${_p.name} ته ولېږئ. څوک چې دا کوډ ولري، ننوتلای شي.', style: Look.text(15.5, color: c.dim)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: c.page, border: Border.all(color: c.line, width: 1.5), borderRadius: BorderRadius.circular(8)),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SelectableText(invite, maxLines: 1, textDirection: TextDirection.ltr, style: Look.title(17, color: c.ink)),
                ),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: KeyButton('په واټساپ یې ولېږئ',
                      icon: Icons.send_rounded,
                      onPressed: () => launchUrl(Uri.https('wa.me', '/', {'text': invitation(_p.name, invite)}), mode: LaunchMode.externalApplication)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: KeyButton('کاپي', icon: Icons.copy_rounded, kind: KeyKind.plain, onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: invitation(_p.name, invite)));
                    if (context.mounted) toast(context, 'بلنه کاپي شوه. اوس یې هر چېرته پېسټ کړئ.');
                  }),
                ),
              ]),
            ]),
          ),
        ],
        Heading('کار یې: ${howLong(_p.hours)}', trailing: Text(whenWas(_p.last), style: Look.text(15.5, color: c.dim))),
        Tally(
          waiting: _p.waiting,
          yes: _p.yes,
          no: _p.no,
          onTap: (state, title) => _open(state == 'waiting' ? JudgePage(_p) : ClipsPage(title, state, who: _p.id)),
        ),
        if (_p.yes.clips > 0) ...[const Heading('منل شوي غږونه یې'), Conditions(_p.yes)],
        if (invite != null) ...[
          const Heading('اجازه'),
          Leaf(
            padding: EdgeInsets.zero,
            child: Column(children: [
              SwitchListTile(
                title: Text('کار کولای شي', style: Look.title(15.5, color: c.ink)),
                subtitle: Text('بند یې کړئ، نو بیا څه نه شي لېږلای. کار یې پاتې کېږي.', style: Look.text(15.5, color: c.dim, height: 1.5)),
                value: _on,
                onChanged: _switch,
              ),
              Divider(height: 1.5, thickness: 1.5, color: c.line),
              line(Icons.key_rounded, 'نوې بلنه', 'که پخوانۍ بلنه د بل چا لاس ته ورغلې وي', _newCode),
              Divider(height: 1.5, thickness: 1.5, color: c.line),
              line(Icons.person_remove_rounded, 'لرې یې کړئ', 'کس او ټول غږونه یې پاکېږي', _forget, color: c.no),
            ]),
          ),
        ],
      ]),
    );
  }
}
