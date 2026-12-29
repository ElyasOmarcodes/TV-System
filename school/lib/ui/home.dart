import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'clips.dart';
import 'kit.dart';
import 'look.dart';
import 'people.dart';
import 'scope.dart';
import 'training.dart';
import 'words.dart';
import 'work.dart';

/// The rooms of the owner.
enum Place {
  home('کور', Icons.home_rounded),
  review('کتنه', Icons.hearing_rounded),
  people('کارکوونکي', Icons.groups_rounded),
  training('روزنه', Icons.school_rounded),
  work('زما ښوونه', Icons.mic_rounded);

  const Place(this.title, this.icon);
  final String title;
  final IconData icon;

  Widget get body => switch (this) {
        home => const _Desk(),
        review => const ReviewBody(),
        people => const PeopleBody(),
        training => const TrainingBody(),
        work => const WorkBody(),
      };
}

Future<void> _leave(BuildContext context, Teacher teacher) async {
  final owner = teacher.me?.isOwner ?? false;
  if (await sure(context, 'له ښوونځي ووځئ؟', owner ? 'هېڅ شی نه پاکېږي. بیا په خپل ټوکن راتلای شئ.' : 'هېڅ شی نه پاکېږي. بیا به خپله بلنه ولیکئ.', 'وځم')) {
    teacher.leave();
  }
}

/// The owner's program: on a phone the desk, and rooms that open from it;
/// on a wide screen all rooms beside it.
class OwnerHome extends StatefulWidget {
  const OwnerHome({super.key});

  @override
  State<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<OwnerHome> {
  late final Teacher _teacher = Scope.of(context).teacher;
  Place _place = Place.home;

  void _go(Place p) {
    setState(() => _place = p);
    unawaited(_teacher.refresh());
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 900) return const Scaffold(body: _Desk());
    final c = Look.of(context);
    return Scaffold(
      body: Row(children: [
        Container(
          width: 250,
          decoration: BoxDecoration(color: c.paper, border: BorderDirectional(end: BorderSide(color: c.line, width: 1.5))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
              child: Row(children: [const Mark(), const SizedBox(width: 12), Expanded(child: Text(programName, style: Look.title(16, color: c.ink)))]),
            ),
            for (final p in Place.values)
              Material(
                color: p == _place ? c.page : Colors.transparent,
                child: InkWell(
                  key: Key('room-${p.name}'),
                  onTap: () => _go(p),
                  child: Container(
                    padding: const EdgeInsetsDirectional.fromSTEB(14, 13, 16, 13),
                    decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: p == _place ? Look.marigoldDeep : Colors.transparent, width: 5))),
                    child: Row(children: [
                      Icon(p.icon, size: 24, color: p == _place ? c.ink : c.dim),
                      const SizedBox(width: 12),
                      Expanded(child: Text(p.title, style: Look.title(15.5, color: p == _place ? c.ink : c.dim))),
                      if (p == Place.review)
                        ListenableBuilder(
                          listenable: _teacher,
                          builder: (context, _) => (_teacher.me?.toJudge ?? 0) == 0 ? const SizedBox() : Stamp(digits(_teacher.me!.toJudge), color: c.wait),
                        ),
                    ]),
                  ),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextButton.icon(onPressed: () => _leave(context, _teacher), icon: const Icon(Icons.logout_rounded), label: const Text('وتل')),
            ),
          ]),
        ),
        Expanded(
          child: _place == Place.home
              ? _Desk(go: _go)
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: 1.5))),
                    child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 780), child: SizedBox(width: double.infinity, child: Text(_place.title, style: Look.title(22, color: c.ink))))),
                  ),
                  Expanded(child: KeyedSubtree(key: ValueKey(_place), child: _place.body)),
                ]),
        ),
      ]),
    );
  }
}

/// The owner's desk: the next thing to do on the board, the rooms below.
class _Desk extends StatefulWidget {
  const _Desk({this.go});

  /// On a wide screen the rooms are beside; else they are opened.
  final void Function(Place)? go;

  @override
  State<_Desk> createState() => _DeskState();
}

typedef _Now = ({List<Person> people, Training training});

class _DeskState extends State<_Desk> with Asks<_Desk, _Now> {
  late final Teacher _teacher = Scope.of(context).teacher;

  @override
  Future<_Now> ask() async {
    final both = await Future.wait<Object>([_teacher.room.people(), _teacher.room.training()]);
    return (people: both[0] as List<Person>, training: both[1] as Training);
  }

  @override
  Future<void> load() async {
    unawaited(_teacher.refresh());
    await super.load();
  }

  Future<void> _open(Place p) async {
    if (widget.go case final go?) return go(p);
    await openPage<void>(context, Sheet(p.title, body: p.body));
    if (mounted) await load();
  }

  /// One sentence and one button: nobody has to look for what comes next.
  Widget _board(_Now? v, Me? me) {
    Widget board(String say, String? more, [String? label, IconData? icon, Place? to]) => Blackboard(
          top: MediaQuery.paddingOf(context).top,
          above: Row(children: [
            if (widget.go == null) ...[const Mark(size: 40, onBoard: true), const SizedBox(width: 10)],
            Expanded(child: Text(me == null ? 'سلام' : 'سلام، ${me.name}', style: Look.title(16, color: Look.chalkDim))),
            if (widget.go == null)
              IconButton(tooltip: 'وتل', color: Look.chalkDim, onPressed: () => _leave(context, _teacher), icon: const Icon(Icons.logout_rounded)),
          ]),
          say: say,
          more: more,
          action: label == null ? null : KeyButton(label, key: const Key('next'), icon: icon, tall: 56, onPressed: () => _open(to!)),
        );
    if (v == null) return board('ستاسو ښوونځی پرانیستل کېږي…', null);
    final t = v.training, run = t.running;
    final wait = t.waiting;
    if (v.people.every((p) => p.invite == null) && wait == 0 && t.fresh.clips == 0 && run == null) {
      return board('لومړی خپل ملګري ور وبولئ', 'هر یو ته بلنه لېږئ. د هغوی کار بیا همدلته راځي.', 'کس ورزیات کړئ', Icons.person_add_rounded, Place.people);
    }
    if (run != null && run.state != 'training') {
      return board(run.state == 'stopped' ? 'روزنه نیمایي کې ودرېده' : 'روزنه چمتو ده. په کېګل کې یې پیل کړئ.', '${howLong(run.hours)} منل شوی غږ پکې دی.', 'ګامونه وګورئ', Icons.school_rounded, Place.training);
    }
    if (wait > 0) {
      return board('${digits(wait)} ټوټې ستاسو پرېکړې ته په تمه دي', 'غږ واورئ، متن وګورئ، بیا یې ومنئ یا رد کړئ.', 'کتنه پیل کړئ', Icons.hearing_rounded, Place.review);
    }
    if (run != null) return board('سمّاع همدا اوس زده کړه کوي', 'پیل: ${whenWas(run.started)}. شاوخوا ۱۱ ساعته وخت نیسي.');
    if (t.fresh.hours >= t.goal) {
      return board('بس دي! ${howLong(t.fresh.hours)} چمتو دي', 'اوس د سمّاع روزنه پیلولای شئ.', 'روزنه چمتو کړئ', Icons.school_rounded, Place.training);
    }
    return board('ټول کار مو کتلی دی', 'د راتلونکې روزنې لپاره لا ${howLong(t.goal - t.fresh.hours)} غږ پکار دی.', 'پخپله هم ښوونه وکړئ', Icons.mic_rounded, Place.work);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) => Loaded<_Now>(
          above: _board(value, _teacher.me),
          value: value,
          trouble: trouble,
          load: load,
          builder: (context, v) {
            final c = Look.of(context);
            final t = v.training, me = _teacher.me;
            final others = [for (final p in v.people) if (p.invite != null) p];
            final now = DateTime.now();
            final lately = others.where((p) => p.last != null && now.difference(p.last!).inHours < 24).length;
            return [
              Entry(Icons.hearing_rounded, 'کتنه', t.waiting == 0 ? 'اوس د کتلو څه نشته' : 'د کارکوونکو کار واورئ، ومنئ یا رد کړئ',
                  key: const Key('open-review'), trailing: t.waiting == 0 ? null : Stamp(digits(t.waiting), color: c.wait), onTap: () => _open(Place.review)),
              const SizedBox(height: 10),
              Entry(
                  Icons.groups_rounded,
                  'کارکوونکي',
                  others.isEmpty ? 'لا مو څوک نه دي بللي' : '${digits(others.length)} کسان${lately == 0 ? '' : '، ${digits(lately)} یې په وروستیو ۲۴ ساعتونو کې راغلي'}',
                  key: const Key('open-people'),
                  onTap: () => _open(Place.people)),
              const SizedBox(height: 10),
              Entry(Icons.school_rounded, 'روزنه', t.fresh.clips == 0 ? 'لومړی ${digits(t.goal.round())} ساعته منل شوی غږ پکار دی' : '${howLong(t.fresh.hours)} له ${digits(t.goal.round())} ساعتونو چمتو',
                  key: const Key('open-training'),
                  below: Measure(t.goal == 0 ? 0 : (t.fresh.hours / t.goal).clamp(0.0, 1.0)),
                  onTap: () => _open(Place.training)),
              const SizedBox(height: 10),
              Entry(Icons.mic_rounded, 'زما ښوونه', (me?.open.clips ?? 0) > 0 ? '${digits(me!.open.clips)} ټوټې ستاسو سمون ته په تمه دي' : 'پخپله غږ ثبت کړئ یا فایل راوړئ',
                  key: const Key('open-work'), onTap: () => _open(Place.work)),
              if (t.learnt > 0) ...[
                const SizedBox(height: 18),
                Text('سمّاع تر اوسه له تاسو ټولو ${howLong(t.learnt)} زده کړي دي.', textAlign: TextAlign.center, style: Look.text(16, color: c.dim)),
              ],
            ];
          },
        ),
      );
}

/// Who was invited has one page: what to do now, and what became of it.
class WorkerHome extends StatefulWidget {
  const WorkerHome({super.key});

  @override
  State<WorkerHome> createState() => _WorkerHomeState();
}

class _WorkerHomeState extends State<WorkerHome> {
  late final Teacher _teacher = Scope.of(context).teacher;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) {
          final me = _teacher.me;
          final open = me?.open.clips ?? 0, no = me?.no.clips ?? 0;
          Future<void> to(Widget page) async {
            await openPage<void>(context, page);
            unawaited(_teacher.refresh());
          }

          final top = Row(children: [
            const Mark(size: 40, onBoard: true),
            const SizedBox(width: 10),
            Expanded(child: Text(me == null ? 'سلام' : 'سلام، ${me.name}', style: Look.title(16, color: Look.chalkDim))),
            IconButton(tooltip: 'وتل', color: Look.chalkDim, onPressed: () => _leave(context, _teacher), icon: const Icon(Icons.logout_rounded)),
          ]);
          final inset = MediaQuery.paddingOf(context).top;
          return Scaffold(
            body: WorkBody(
              above: open > 0
                  ? Blackboard(
                      top: inset,
                      above: top,
                      say: '${digits(open)} ټوټې ستاسو سمون ته په تمه دي',
                      more: 'غږ واورئ، او د متن تېروتنې یې سمې کړئ.',
                      action: KeyButton('متن سم کړئ', key: const Key('next'), icon: Icons.edit_note_rounded, tall: 56, onPressed: () => to(const CorrectPage())),
                    )
                  : Blackboard(
                      top: inset,
                      above: top,
                      say: me == null ? 'ستاسو ښوونځی پرانیستل کېږي…' : 'سمّاع ستاسو غږ ته په تمه دی',
                      more: me == null ? null : (no > 0 ? '${digits(no)} ټوټې مدیر بېرته لېږلې؛ لاندې یې وګورئ.' : 'څو دقیقې خبرې وکړئ، بیا یې متن سم کړئ.'),
                      action: me == null
                          ? null
                          : KeyButton('غږ ثبت کړئ', key: const Key('next'), icon: Icons.mic_rounded, tall: 56, onPressed: () => to(const RecordPage())),
                    ),
            ),
          );
        },
      );
}
