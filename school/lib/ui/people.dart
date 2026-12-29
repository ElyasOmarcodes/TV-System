import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'charts.dart';
import 'kit.dart';
import 'library.dart';
import 'look.dart';
import 'motion.dart';
import 'review.dart';
import 'scope.dart';
import 'words.dart';

bool _today(DateTime? t) => t != null && DateTime.now().difference(t).inHours < 20;

/// Everybody who was invited.
class PeopleBody extends StatefulWidget {
  const PeopleBody({super.key});

  @override
  State<PeopleBody> createState() => _PeopleBodyState();
}

class _PeopleBodyState extends State<PeopleBody> with Asks<PeopleBody, List<Person>> {
  late final Teacher _teacher = Scope.of(context).teacher;
  String _sort = 'last';
  String _find = '';

  @override
  Future<List<Person>> fetch() => _teacher.room.people();

  Future<void> _open(Person p) async {
    await openPage<void>(context, PersonPage(p));
    if (mounted) await load();
  }

  Future<void> _add() async {
    final name = await write(context, icon: Icons.person_add_rounded, tone: Tone.sky, title: 'څوک ور بولئ؟', text: 'نوم یې ولیکئ. بیا به بلنه ور ولېږئ.', hint: 'لکه: احمد', yes: 'زیات یې کړئ',
        wrong: (v) => v.trim().isEmpty ? 'نوم ولیکئ.' : null);
    if (name == null || !mounted) return;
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
          final l = Look.of(context), others = [for (final p in all) if (p.invite != null) p];
          final list = [for (final p in all) if (_find.isEmpty || p.name.contains(_find)) p]
            ..sort((a, b) => switch (_sort) {
                  'hours' => b.yes.hours.compareTo(a.yes.hours),
                  'name' => a.name.compareTo(b.name),
                  _ => (b.last ?? DateTime(2000)).compareTo(a.last ?? DateTime(2000)),
                });
          final most = all.fold(0.0, (a, p) => p.yes.hours > a ? p.yes.hours : a);
          return [
            Press(
              key: const Key('add-person'),
              onTap: _add,
              deep: 0.02,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                decoration: ShapeDecoration(gradient: Tone.sky.sweep, shape: Look.round(30), shadows: l.shade(Tone.sky.deep, 0.9)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('نوی کس ور وبولئ', style: l.head.copyWith(color: Colors.white)),
                      Text(others.isEmpty ? 'لا مو څوک نه دي بللي' : '${digits(others.length)} کسان لرئ، ${digits(others.where((p) => _today(p.last)).length)} نن راغلي', style: l.body.copyWith(color: Colors.white)),
                    ]),
                  ),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: ShapeDecoration(color: Colors.white, shape: Look.round(21)),
                    child: Icon(Icons.person_add_rounded, size: 30, color: Tone.sky.deep),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            Pick<String>(value: _sort, tone: Tone.sky, of: const {'last': ('وروستي', Icons.schedule_rounded), 'hours': ('ډېر کار', Icons.emoji_events_rounded), 'name': ('نوم', Icons.sort_by_alpha_rounded)}, onPick: (v) => setState(() => _sort = v)),
            if (all.length > 8)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextField(decoration: InputDecoration(hintText: 'نوم وپلټئ', prefixIcon: Icon(Icons.search_rounded, color: l.dim)), onChanged: (v) => setState(() => _find = v.trim())),
              ),
            const SizedBox(height: 14),
            for (final (i, p) in list.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Leaf(
                  key: Key('person-${p.id}'),
                  round: 26,
                  pad: const EdgeInsetsDirectional.fromSTEB(14, 13, 12, 13),
                  onTap: () => _open(p),
                  child: Row(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      Face(p.name, on: p.on, size: 52, fresh: p.on && _today(p.last)),
                      if (_sort == 'hours' && i < 3 && p.yes.hours > 0)
                        PositionedDirectional(top: -8, start: -6, child: Icon(Icons.emoji_events_rounded, size: 22, color: const [Color(0xFFFFB31F), Color(0xFFA8B0C4), Color(0xFFD08A55)][i])),
                    ]),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Flexible(child: Text(p.invite == null ? '${p.name} (تاسو)' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.title)),
                          if (p.judge && p.invite != null) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.fact_check_rounded, size: 18, color: Tone.coral.word(l), semanticLabel: 'کتونکی')),
                          if (p.trust) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.verified_rounded, size: 18, color: Tone.sky.word(l), semanticLabel: 'باوري')),
                        ]),
                        Text(!p.on ? 'بند دی' : [if (p.yes.clips > 0) 'منل شوي ${howLong(p.yes.hours)}', whenWas(p.last)].join(' · '), style: l.small),
                        if (_sort == 'hours' && most > 0) Padding(padding: const EdgeInsets.only(top: 7), child: Meter(p.yes.hours / most, tall: 6, tone: Tone.sky)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    if (p.waiting.clips > 0) Tag('${digits(p.waiting.clips)} په تمه', tone: Tone.amber),
                    Icon(Icons.chevron_right_rounded, color: l.faint),
                  ]),
                ),
              ),
          ];
        },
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
  late bool _trust = _p.trust;
  late bool _judge = _p.judge;
  late String _name = _p.name;
  late String? _invite = _p.invite;
  int _days = 7;

  Future<void> _load() async {
    final all = await _teacher.room.people();
    final p = all.where((p) => p.id == _p.id).firstOrNull;
    if (p != null && mounted) setState(() => _p = p);
  }

  Future<void> _open(Widget page) async {
    await openPage<void>(context, page);
    unawaited(_teacher.refresh());
    if (mounted) await attempt(context, _load);
  }

  Future<void> _switch(bool on) async {
    setState(() => _on = on);
    if (!await attempt(context, () => _teacher.room.changePerson(_p.id, on: on)) && mounted) setState(() => _on = !on);
  }

  Future<void> _judging(bool on) async {
    if (on && !await sure(context, '$_name دې هم کتنه وکړي؟', '$_name به د نورو ټوټې اورېدلای، سمولای، منلای او ردولای شي. خپلې ټوټې به یې بل څوک ګوري. دا یوازې هغه چا ته ورکړئ چې ژبه او لیکدود یې ښه وي.', 'هو، واک ورکوم', danger: false, icon: Icons.fact_check_rounded)) return;
    if (!mounted) return;
    setState(() => _judge = on);
    if (!await attempt(context, () => _teacher.room.changePerson(_p.id, judge: on)) && mounted) setState(() => _judge = !on);
  }

  Future<void> _trusting(bool on) async {
    if (on && !await sure(context, 'پر $_name باور وکړئ؟', 'د $_name کار به بې ستاسو له اورېدو منل کېږي. یوازې د هغه چا لپاره یې روښانه کړئ چې کار یې تل سم وي.', 'هو، باور کوم', danger: false, icon: Icons.verified_rounded)) return;
    if (!mounted) return;
    setState(() => _trust = on);
    if (!await attempt(context, () => _teacher.room.changePerson(_p.id, trust: on)) && mounted) setState(() => _trust = !on);
  }

  Future<void> _rename() async {
    final name = await write(context, icon: Icons.edit_rounded, tone: Tone.sky, title: 'نوم بدل کړئ', start: _name, yes: 'وساتئ', wrong: (v) => v.trim().isEmpty ? 'نوم ولیکئ.' : null);
    if (name == null || !mounted) return;
    if (await attempt(context, () => _teacher.room.changePerson(_p.id, name: name.trim())) && mounted) setState(() => _name = name.trim());
  }

  Future<void> _newCode() async {
    if (!await sure(context, 'نوې بلنه جوړه کړئ؟', 'پخوانۍ بلنه به نوره کار نه کوي. $_name ته به نوې لېږئ.', 'نوې یې جوړه کړئ', danger: false, icon: Icons.key_rounded) || !mounted) return;
    String? code;
    if (await attempt(context, () async => code = await _teacher.room.changePerson(_p.id, newCode: true)) && mounted) setState(() => _invite = code);
  }

  Future<void> _forget() async {
    if (!await sure(context, '$_name لرې کړئ؟', 'د $_name ټول غږونه او متنونه به هم د تل لپاره پاک شي، منل شوي هم.', 'ټول پاک کړئ') || !mounted) return;
    if (await attempt(context, () => _teacher.room.forgetPerson(_p.id)) && mounted) Navigator.of(context).pop();
  }

  Future<void> _message(String text) async {
    final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) toast(context, 'واټس‌اپ پرانیستل نه شو. بلنه کاپي او پخپله یې ولېږئ.');
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), invite = _invite, sent = _p.waiting.clips + _p.yes.clips + _p.no.clips;
    final part = _p.accepted;
    return Stage(
      _name,
      under: _on ? whenWas(_p.last) : 'بند دی',
      tone: Tone.sky,
      actions: [if (_teacher.can('trust') && _p.invite != null) Dot(Icons.edit_rounded, tip: 'نوم بدل کړئ', onTap: _rename)],
      body: Pages([
        for (final (i, w) in <Widget>[
          if (invite != null && (sent == 0 || invite != _p.invite)) _inviteCard(context, invite),
          if (_p.waiting.clips > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Cta('${digits(_p.waiting.clips)} ټوټې واورئ او پرېکړه وکړئ', icon: Icons.headphones_rounded, tone: Tone.coral, onTap: () => _open(JudgePage(person: _p))),
            ),
          Tally(waiting: _p.waiting, yes: _p.yes, no: _p.no, onTap: (state) => _open(LibraryPage(_name, start: Search(states: [state], who: _p.id)))),
          if (_p.days.any((d) => d > 0)) ...[
            const SizedBox(height: 16),
            Leaf(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text('د ورځو کار', style: l.title)),
                  SizedBox(width: 150, child: Pick<int>(tall: 38, value: _days, of: const {7: ('اوونۍ', null), 30: ('میاشت', null)}, onPick: (v) => setState(() => _days = v))),
                ]),
                const SizedBox(height: 14),
                DaysChart([('لېږل شوي', l.key, _p.days)], days: _days, tall: 130),
              ]),
            ),
          ],
          if (sent > 0) ...[
            const Part('د کار ډول'),
            Leaf(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (part != null) ...[
                  Text('له سلو څخه ${digits(part)} ټوټې منل شوې', style: l.title),
                  const SizedBox(height: 9),
                  Meter(part / 100, tone: Tone.leaf),
                  const SizedBox(height: 16),
                ],
                Conditions(_p.yes.clips + _p.waiting.clips == 0 ? _p.no : (_p.waiting.clips > _p.yes.clips ? _p.waiting : _p.yes)),
                const SizedBox(height: 14),
                Cta('ټولې ټوټې یې وګورئ', icon: Icons.library_music_rounded, kind: Kind.soft, tone: Tone.sky, tall: 48, onTap: () => _open(LibraryPage(_name, start: Search(who: _p.id)))),
              ]),
            ),
          ],
          if (_p.invite != null) ...[
            const Part('واک او بلنه'),
            Rows([
              if (_teacher.can('trust'))
                Row2(icon: Icons.verified_rounded, tone: Tone.sky, title: 'باوري کس', text: 'کار یې بې کتنې منل کېږي', end: Switch(value: _trust, onChanged: _trusting), onTap: () => _trusting(!_trust)),
              if (_teacher.can('judge'))
                Row2(key: const Key('may-judge'), icon: Icons.fact_check_rounded, tone: Tone.coral, title: 'کتونکی', text: _p.judged > 0 ? 'د نورو ${digits(_p.judged)} ټوټې یې کتلې دي' : 'د نورو ټوټې منلای او ردولای شي', end: Switch(value: _judge, onChanged: _judging), onTap: () => _judging(!_judge)),
              Row2(icon: Icons.door_front_door_rounded, tone: Tone.leaf, title: _on ? 'ننوتلای شي' : 'بند دی', text: 'بند یې کړئ، نو نه راځي؛ کار یې پاتې کېږي', end: Switch(value: _on, onChanged: _switch), onTap: () => _switch(!_on)),
              if (invite != null) Row2(icon: Icons.mail_rounded, tone: Tone.violet, title: 'بلنه یې بیا ولېږئ', text: 'هماغه پخوانی کوډ', onTap: () => _message(invitation(_name, invite))),
              Row2(icon: Icons.key_rounded, tone: Tone.amber, title: 'نوې بلنه', text: 'که پخوانۍ د بل چا لاس ته ورغلې وي', onTap: _newCode),
              Row2(icon: Icons.delete_outline_rounded, color: l.no, title: 'لرې یې کړئ', text: 'له ټولو غږونو او متنونو سره', onTap: _forget),
            ]),
          ],
        ].indexed)
          Rise(i, child: w),
      ]),
    );
  }

  Widget _inviteCard(BuildContext context, String invite) {
    final l = Look.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Leaf(
        pad: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Gem(Icons.mail_rounded, Tone.violet),
            const SizedBox(width: 14),
            Expanded(child: Text('دا بلنه $_name ته ولېږئ', style: l.title)),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            decoration: ShapeDecoration(color: Tone.violet.veil(l), shape: Look.round(20)),
            child: SelectableText(invite, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: l.head.copyWith(letterSpacing: 0.6)),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Cta('واټس‌اپ', icon: Icons.send_rounded, kind: Kind.yes, onTap: () => _message(invitation(_name, invite)))),
            const SizedBox(width: 10),
            Expanded(
              child: Cta('کاپي', icon: Icons.copy_rounded, kind: Kind.plain, onTap: () async {
                await Clipboard.setData(ClipboardData(text: invitation(_name, invite)));
                if (context.mounted) toast(context, 'بلنه کاپي شوه. اوس یې هر چېرې پېسټ کولای شئ.', icon: Icons.copy_rounded);
              }),
            ),
          ]),
        ]),
      ),
    );
  }
}
