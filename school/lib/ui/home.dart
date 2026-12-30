import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'bring.dart';
import 'charts.dart';
import 'files.dart';
import 'kit.dart';
import 'library.dart';
import 'look.dart';
import 'motion.dart';
import 'review.dart';
import 'pieces.dart';
import 'scope.dart';
import 'shell.dart';
import 'words.dart';

String _hello(String? name) {
  final h = DateTime.now().hour;
  final part = h < 4 ? 'شپه مو پخیر' : (h < 11 ? 'سهار مو پخیر' : (h < 17 ? 'ورځ مو پخیر' : (h < 21 ? 'ماښام مو پخیر' : 'شپه مو پخیر')));
  return name == null ? part : '$part، $name';
}

/// What the owner says to all, until it is put away.
Widget? _word(Teacher teacher) {
  final me = teacher.me, seen = teacher.keep.seen;
  if (me == null || me.isOwner || me.notice.isEmpty || seen.value == me.notice) return null;
  return Padding(padding: const EdgeInsets.only(bottom: 16), child: Notice('${me.owner}: ${me.notice}', tone: Tone.coral, icon: Icons.campaign_rounded, onClose: () => seen.value = me.notice));
}

/// The silk with the one thing that comes next.
class Hero2 extends StatelessWidget {
  const Hero2({super.key, required this.above, required this.say, this.more, this.action, this.icon, this.onTap, this.side});

  final String above;
  final String say;
  final String? more;
  final String? action;
  final IconData? icon;
  final VoidCallback? onTap;

  /// What stands at the other end, where there is room.
  final Widget? side;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), wide = MediaQuery.sizeOf(context).width >= 700;
    return DecoratedBox(
      decoration: ShapeDecoration(shape: Look.round(36), shadows: l.shade(l.accent.silk[1], 1)),
      child: Silk(
        colors: l.accent.silk,
        shape: Look.round(36),
        child: Padding(
          padding: EdgeInsets.all(wide ? 30 : 22),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(above, style: l.body.copyWith(color: Colors.white.withValues(alpha: 0.95))),
                const SizedBox(height: 4),
                Text(say, style: l.huge.copyWith(color: Colors.white, fontSize: wide ? 31 : 25, height: 1.5)),
                if (more != null) Text(more!, style: l.body.copyWith(color: Colors.white)),
                if (action != null) ...[
                  const SizedBox(height: 18),
                  Press(
                    key: const Key('next'),
                    onTap: onTap,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 54),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      decoration: ShapeDecoration(color: Colors.white, shape: Look.round(20)),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (icon != null) ...[Icon(icon, color: l.accent.key), const SizedBox(width: 10)],
                          Text(action!, style: l.title.copyWith(color: l.accent.key)),
                        ]),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            if (side != null && (wide || MediaQuery.textScalerOf(context).scale(10) < 12)) ...[const SizedBox(width: 14), side!],
          ]),
        ),
      ),
    );
  }
}

/// A white ring on the silk.
class _HeroRing extends StatelessWidget {
  const _HeroRing(this.part, this.big, this.small);
  final double part;
  final String big;
  final String small;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Ring(
      part,
      size: 116,
      thick: 11,
      colors: const [Colors.white, Colors.white],
      track: Colors.white.withValues(alpha: 0.24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(big, style: l.huge.copyWith(color: Colors.white, height: 1.25)),
        Text(small, style: l.small.copyWith(color: Colors.white, height: 1.25)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- the owner
typedef _Now = ({Training training, Overview? all, List<Person> people});

/// All of the class on one page: what comes next, how it goes, and every way
/// from here.
class OwnerHome extends StatefulWidget {
  const OwnerHome({super.key, required this.go});
  final void Function(Place) go;

  @override
  State<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<OwnerHome> with Asks<OwnerHome, _Now> {
  late final Teacher _teacher = Scope.of(context).teacher;
  int _days = 7;

  @override
  void initState() {
    super.initState();
    _teacher.arrived.addListener(load);
  }

  @override
  void dispose() {
    _teacher.arrived.removeListener(load);
    super.dispose();
  }

  @override
  Future<_Now> fetch() async {
    if (_teacher.me == null) await _teacher.refresh();
    final got = await Future.wait<Object?>([_teacher.room.training(), _teacher.room.people(), if (_teacher.can('overview')) _teacher.room.overview()]);
    return (training: got[0]! as Training, people: got[1]! as List<Person>, all: got.length > 2 ? got[2] as Overview? : null);
  }

  @override
  Future<void> load() async {
    unawaited(_teacher.refresh());
    await super.load();
  }

  /// One sentence and one key: nobody has to look for what comes next.
  Widget _hero(_Now? v, Me? me) {
    final hello = _hello(me?.name);
    Hero2 hero(String say, [String? more, String? action, IconData? icon, Place? to, Widget? side]) =>
        Hero2(above: hello, say: say, more: more, action: action, icon: icon, onTap: to == null ? null : () => widget.go(to), side: side);
    if (v == null) return hero(trouble == null ? 'ستاسو ښوونځی پرانیستل کېږي…' : 'ښوونځي ته ونه رسېدو');
    final t = v.training, run = t.running;
    // What other judges have now is theirs.
    final wait = _teacher.can('queue') ? me?.toJudge ?? t.waiting : t.waiting;
    final part = t.goal == 0 ? 0.0 : t.fresh.hours / t.goal;
    final ring = _HeroRing(part, '${digits((part * 100).clamp(0, 999).round())}٪', 'د روزنې هدف');
    if (v.people.every((p) => p.isOwner) && wait == 0 && t.fresh.clips == 0 && run == null) {
      return hero('لومړی خپل ملګري ور وبولئ', 'هر یو ته بلنه لېږئ. د هغوی کار بیا همدلته راځي.', 'کس ورزیات کړئ', Icons.person_add_rounded, Place.people);
    }
    if (run != null && run.state != 'training' && (wait == 0 || run.state == 'stopped')) {
      return hero(run.state == 'stopped' ? 'روزنه نیمایي کې ودرېده' : '${packName(run.n)} چمتو ده. په کېګل کې یې پیل کړئ.', '${howLong(run.hours)} منل شوی غږ پکې دی. نوي غږونه د راتلونکې بستې لپاره راټولېږي.', 'ګامونه وګورئ', Icons.rocket_launch_rounded, Place.training);
    }
    if (wait > 0) return hero('${digits(wait)} ټوټې کتنې ته په تمه دي', null, 'کتنه پیل کړئ', Icons.headphones_rounded, Place.review, ring);
    if (run != null) return hero('سمّاع همدا اوس زده کړه کوي', 'پیل: ${whenWas(run.started)}. شاوخوا ۱۱ ساعته وخت نیسي.', 'وګورئ', Icons.school_rounded, Place.training);
    if (part >= 1) return hero('بس دي! ${howLong(t.fresh.hours)} چمتو دي', 'اوس د سمّاع روزنه پیلولای شئ.', 'روزنه چمتو کړئ', Icons.rocket_launch_rounded, Place.training, ring);
    return hero('ټول کار مو کتلی دی', 'د راتلونکې روزنې لپاره لا ${howLong(t.goal - t.fresh.hours)} غږ پکار دی.', 'پخپله هم ښوونه وکړئ', Icons.auto_awesome_rounded, Place.teach, ring);
  }

  Future<void> _library(String title, Search s) async {
    await openPage<void>(context, LibraryPage(title, start: s));
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_teacher, _teacher.keep.seen]),
        builder: (context, _) => Loaded<_Now>(
          wide: 1080,
          above: [_hero(value, _teacher.me), const SizedBox(height: 18)],
          value: value,
          trouble: trouble,
          load: load,
          builder: (context, v) {
            final l = Look.of(context), t = v.training, o = v.all, me = _teacher.me;
            final others = [for (final p in v.people) if (!p.isOwner) p];
            final hours = o?.yes.hours ?? t.fresh.hours + t.learnt;
            final wide = MediaQuery.sizeOf(context).width >= 1100;
            Widget pair(Widget a, Widget? b, {int fa = 3, int fb = 2}) => b == null
                ? a
                : wide
                    ? IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: fa, child: a), const SizedBox(width: 16), Expanded(flex: fb, child: b)]))
                    : Column(children: [a, const SizedBox(height: 16), b]);
            Widget card(String title, Widget child, {Widget? end}) => Leaf(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [Expanded(child: Text(title, style: l.title)), ?end]),
                    const SizedBox(height: 14),
                    child,
                  ]),
                );
            return [
              ?_word(_teacher),
              for (final s in _teacher.sending) Padding(padding: const EdgeInsets.only(bottom: 12), child: OnItsWay(s)),
              Grid(least: 145, gap: 12, children: [
                Stat(Icons.check_circle_rounded, Tone.leaf, 'منل شوی غږ', Count(hours, write: howLong, style: l.huge.copyWith(fontSize: 22)),
                    more: o == null ? null : '${digits(o.yes.clips)} ټوټې', onTap: () => _library('منل شوي غږونه', const Search(states: ['yes']))),
                Stat(Icons.schedule_rounded, Tone.amber, 'په تمه', Count(t.waiting.toDouble(), write: (x) => digits(x.round()), style: l.huge.copyWith(fontSize: 22)),
                    more: o == null ? null : howLong(o.waiting.hours), onTap: () => widget.go(Place.review)),
                Stat(Icons.groups_rounded, Tone.sky, 'کارکوونکي', Count(others.length.toDouble(), write: (x) => digits(x.round()), style: l.huge.copyWith(fontSize: 22)),
                    more: o == null ? null : '${digits(o.active)} په دې اوونۍ کې', onTap: () => widget.go(Place.people)),
                Stat(Icons.school_rounded, Tone.violet, 'سمّاع زده کړي', Count(t.learnt, write: howLong, style: l.huge.copyWith(fontSize: 22)), more: '${digits(t.orders.where((x) => x.state == 'done').length)} روزنې', onTap: () => widget.go(Place.training)),
              ]),
              const Part('څه به کوئ؟'),
              Grid(least: 150, children: [
                Tile(Icons.headphones_rounded, Tone.coral, 'کتنه', t.waiting == 0 ? 'اوس څه نشته' : 'واورئ، ومنئ یا رد کړئ', key: const Key('open-review'), badge: _teacher.can('queue') ? me?.toJudge ?? t.waiting : t.waiting, onTap: () => widget.go(Place.review)),
                Tile(Icons.groups_rounded, Tone.sky, 'کسان', others.isEmpty ? 'ملګري ور وبولئ' : 'بلنې، کار او واک', key: const Key('open-people'), onTap: () => widget.go(Place.people)),
                Tile(Icons.rocket_launch_rounded, Tone.violet, 'روزنه', 'راتلونکې بسته: ${howLong(t.fresh.hours)}', key: const Key('open-training'), onTap: () => widget.go(Place.training)),
                Tile(Icons.mic_rounded, Tone.rose, 'زما ښوونه', (me?.open.clips ?? 0) > 0 ? '${digits(me!.open.clips)} ټوټې سمول غواړي' : 'غږ، جملې، فایل، راډیو', key: const Key('open-work'), badge: me?.open.clips ?? 0, onTap: () => widget.go(Place.teach)),
                Tile(Icons.library_music_rounded, Tone.leaf, 'کتابتون', 'ټول غږونه، په لټون', key: const Key('open-library'), onTap: () => widget.go(Place.library)),
                if (_teacher.may(Right.lines)) Tile(Icons.menu_book_rounded, Tone.amber, 'جملې', o == null || o.lines == 0 ? 'د لوستلو جملې راوړئ' : '${digits(o.lines)} جملې د لوستلو لپاره', key: const Key('open-lines'), onTap: () => widget.go(Place.lines)),
                Tile(Icons.auto_awesome_rounded, Tone.orchid, 'سمّاع وازمویئ', 'خبرې وکړئ، دی یې لیکي', key: const Key('open-try'), onTap: () => widget.go(Place.trial)),
                Tile(Icons.settings_rounded, Tone.slate, 'تنظیمات', 'بڼه، غږ او قواعد', key: const Key('open-settings'), onTap: () => widget.go(Place.settings)),
              ]),
              if (o != null && (o.yes.clips + o.waiting.clips + o.no.clips) > 0) ...[
                const Part('څنګه روان دي؟'),
                pair(
                  card(
                    'راغلي غږونه',
                    DaysChart([('منل شوي', l.dark ? const Color(0xFF6FDC97) : const Color(0xFF1C8A4C), o.daysYes), ('په تمه', const Color(0xFFFFAE1A), o.daysWaiting)], days: _days),
                    end: SizedBox(width: 150, child: Pick<int>(tall: 38, value: _days, of: const {7: ('اوونۍ', null), 30: ('میاشت', null)}, onPick: (x) => setState(() => _days = x))),
                  ),
                  o.yes.langs.isEmpty ? null : card('د منل شویو غږونو ژبې', Shares.tongues(l, o.yes)),
                ),
              ],
              if (o != null && (o.news.isNotEmpty || o.hard.isNotEmpty)) ...[
                const SizedBox(height: 16),
                pair(
                  o.news.isEmpty
                      ? const SizedBox()
                      : card(
                          'وروستي خبرونه',
                          Column(children: [
                            for (final n in o.news.take(5))
                              InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _library(n.name, Search(who: n.who, sort: 'new')),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 7),
                                  child: Row(children: [
                                    Face(n.name, size: 40),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(n.name, style: l.label),
                                        Text('${digits(n.clips)} ټوټې یې راولېږلې · ${howLong(n.hours)}', style: l.small),
                                      ]),
                                    ),
                                    Text(whenWas(n.at), style: l.small),
                                  ]),
                                ),
                              ),
                          ]),
                        ),
                  o.hard.isEmpty ? null : card('سمّاع ته سختې کلمې', _Hard(o.hard, onWord: (w) => _library('«$w»', Search(words: w)))),
                ),
              ],
            ];
          },
        ),
      );
}

/// Words the model gets wrong most often.
class _Hard extends StatelessWidget {
  const _Hard(this.hard, {required this.onWord});
  final List<({String word, String heard, String lang, int n})> hard;
  final void Function(String) onWord;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), most = hard.first.n;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final h in hard.take(6))
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onWord(h.word),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text(h.word, style: l.title),
                const SizedBox(width: 10),
                Expanded(child: Text(h.heard.isEmpty ? 'نه یې اوري' : 'لیکي: ${h.heard}', maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small)),
                Text('${digits(h.n)} ځله', style: l.small.copyWith(color: l.ink)),
              ]),
              const SizedBox(height: 5),
              Meter(h.n / math.max(1, most), tall: 5, tone: Tone.rose),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- who was invited
/// What to do now, how the day goes, and every way from here.
class WorkerHome extends StatefulWidget {
  const WorkerHome({super.key, required this.go, this.own = false});
  final void Function(Place) go;

  /// The owner's own work, not a home.
  final bool own;

  @override
  State<WorkerHome> createState() => _WorkerHomeState();
}

class _WorkerHomeState extends State<WorkerHome> {
  late final Teacher _teacher = Scope.of(context).teacher;
  int _days = 7;
  bool _was = false;

  @override
  void initState() {
    super.initState();
    if (_teacher.me == null) unawaited(_teacher.refresh());
    _teacher.addListener(_goal);
    _was = _reached;
  }

  @override
  void dispose() {
    _teacher.removeListener(_goal);
    super.dispose();
  }

  bool get _reached => switch (_teacher.me) { final m? => m.minutesToday >= m.daily, _ => true };

  void _goal() {
    if (_reached && !_was && mounted && !widget.own) party(context);
    _was = _reached;
  }

  Future<void> _to(Widget page) async {
    await openPage<void>(context, page);
    unawaited(_teacher.refresh());
  }

  Widget _hero(Me? me) {
    final open = me?.open.clips ?? 0, hello = _hello(me?.name);
    if (me == null) return Hero2(above: hello, say: _teacher.trouble == null ? 'ستاسو ښوونځی پرانیستل کېږي…' : 'ښوونځي ته ونه رسېدو');
    final ring = _HeroRing(me.minutesToday / math.max(1, me.daily), digits(me.minutesToday.round()), 'له ${digits(me.daily)} دقیقو');
    if (open > 0) {
      return Hero2(above: hello, say: '${digits(open)} ټوټې سمون ته په تمه دي', action: 'متن سم کړئ', icon: Icons.edit_note_rounded, onTap: () => _to(const CorrectPage()), side: ring);
    }
    if (_reached) return Hero2(above: hello, say: 'آفرین! نن مو هدف پوره کړ', more: 'که وخت لرئ، نور هم راوړئ.', action: 'غږ ثبت کړئ', icon: Icons.mic_rounded, onTap: () => _to(const RecordPage()), side: ring);
    if (_teacher.can('read') && me.lines > 0) {
      return Hero2(above: hello, say: '${digits(me.lines)} جملې د لوستلو لپاره چمتو دي', action: 'جملې ولولئ', icon: Icons.menu_book_rounded, onTap: () => _to(const ReadPage()), side: ring);
    }
    return Hero2(above: hello, say: 'سمّاع ستاسو غږ ته په تمه دی', action: 'غږ ثبت کړئ', icon: Icons.mic_rounded, onTap: () => _to(const RecordPage()), side: ring);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_teacher, _teacher.keep.seen]),
        builder: (context, _) => Loaded<Me>(
          wide: 1000,
          above: [_hero(_teacher.me), const SizedBox(height: 18)],
          value: _teacher.me,
          trouble: _teacher.trouble,
          load: _teacher.refresh,
          builder: (context, me) {
            final l = Look.of(context), wide = MediaQuery.sizeOf(context).width >= 1100;
            final done = me.waiting.clips + me.yes.clips + me.no.clips;
            final days = Leaf(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 6, children: [
                  Text('د ورځو کار', style: l.title),
                  if (me.streak > 1) Tag('${digits(me.streak)} ورځې پرله‌پسې', icon: Icons.local_fire_department_rounded, tone: Tone.coral),
                ]),
                const SizedBox(height: 14),
                DaysChart([('لېږل شوي', l.key, me.days)], days: _days, tall: 130),
                const SizedBox(height: 14),
                Center(child: SizedBox(width: 190, child: Pick<int>(tall: 38, value: _days, of: const {7: ('اوونۍ', null), 30: ('میاشت', null)}, onPick: (x) => setState(() => _days = x)))),
              ]),
            );
            final mine = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Tally(waiting: me.waiting, yes: me.yes, no: me.no, onTap: (state) => _to(LibraryPage('زما کار', start: Search(states: [state], who: _teacher.myself)))),
              if (me.yes.langs.isNotEmpty) ...[
                const SizedBox(height: 16),
                Leaf(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text('منل شوی غږ', style: l.title), const SizedBox(height: 14), Shares.tongues(l, me.yes)])),
              ],
            ]);
            return [
              ?_word(_teacher),
              for (final s in _teacher.sending) Padding(padding: const EdgeInsets.only(bottom: 12), child: OnItsWay(s)),
              if (me.no.clips > 0 && !me.isOwner)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Leaf(
                    pad: EdgeInsets.zero,
                    child: Row2(icon: Icons.reply_rounded, tone: Tone.rose, title: '${digits(me.no.clips)} ټوټې بېرته راغلې', text: 'دلیل یې وګورئ او سمې یې کړئ', onTap: () => _to(LibraryPage('بېرته راغلې', start: Search(states: const ['no'], who: _teacher.myself)))),
                  ),
                ),
              Grid(least: 150, children: [
                if (!widget.own && me.may(Right.judge)) Tile(Icons.fact_check_rounded, Tone.coral, 'کتنه', me.toJudge > 0 ? 'د نورو ټوټې واورئ او ومنئ' : 'اوس څه په تمه نه دي', key: const Key('judge'), badge: me.toJudge, onTap: () => _teacher.can('queue') ? widget.go(Place.review) : _to(const JudgePage())),
                if (!widget.own && me.may(Right.people)) Tile(Icons.groups_rounded, Tone.sky, 'کسان', 'بلنې او د هر چا کار', key: const Key('open-people'), onTap: () => widget.go(Place.people)),
                if (!widget.own && me.may(Right.train)) Tile(Icons.rocket_launch_rounded, Tone.violet, 'روزنه', 'بستې او پایلې', key: const Key('open-training'), onTap: () => widget.go(Place.training)),
                if (!widget.own && me.may(Right.lines)) Tile(Icons.library_add_rounded, Tone.amber, 'د جملو لېست', 'د لوستلو جملې راوړئ', key: const Key('open-lines'), onTap: () => widget.go(Place.lines)),
                if (me.open.clips > 0) Tile(Icons.edit_note_rounded, Tone.violet, 'متن سم کړئ', 'د هر فایل ټوټې، په لېست کې', key: const Key('correct'), badge: me.open.clips, onTap: () => _to(const PiecesPage())),
                Tile(Icons.mic_rounded, Tone.rose, 'غږ ثبت کړئ', 'خپلې خبرې، په خپله لهجه', key: const Key('record-open'), onTap: () => _to(const RecordPage())),
                if (_teacher.can('read')) Tile(Icons.menu_book_rounded, Tone.amber, 'جملې ولولئ', me.lines > 0 ? '${digits(me.lines)} نوې جملې' : 'یا خپل متن راوړئ', key: const Key('read-open'), onTap: () => _to(const ReadPage())),
                Tile(Icons.audio_file_rounded, Tone.sea, 'فایل راوړئ', 'مرکه، بیان، خبر یا ویډیو', key: const Key('files-open'), onTap: () => _to(const FilesPage())),
                if (me.radio) Tile(Icons.radio_rounded, Tone.sky, 'د راډیو غږونه', 'لنډې ټوټې چې چمتو دي', key: const Key('radio'), onTap: () => bringRadio(context, _teacher)),
                if (_teacher.can('try') && !widget.own) Tile(Icons.auto_awesome_rounded, Tone.orchid, 'سمّاع وازمویئ', 'خبرې وکړئ، دی یې لیکي', key: const Key('open-try'), onTap: () => _to(const TryPage())),
                if (!widget.own) Tile(Icons.library_music_rounded, Tone.leaf, me.may(Right.people) ? 'کتابتون' : 'زما ټولې ټوټې', 'لټون او اورېدل', key: const Key('open-library'), onTap: () => widget.go(Place.library)),
              ]),
              if (done == 0) const _How() else const Part('زما کار'),
              if (done > 0)
                wide && me.days.isNotEmpty
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: days), const SizedBox(width: 16), Expanded(child: mine)])
                    : Column(children: [mine, if (me.days.any((d) => d > 0)) ...[const SizedBox(height: 16), days]]),
            ];
          },
        ),
      );
}

/// The three steps, for whoever is here the first time.
class _How extends StatelessWidget {
  const _How();

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Part('څنګه کار کوي؟'),
      Leaf(
        child: Column(children: [
          for (final (i, (icon, tone, text)) in const [
            (Icons.mic_rounded, Tone.rose, 'غږ ثبت کړئ یا یې راوړئ. سمّاع لومړی پخپله لیکي.'),
            (Icons.edit_note_rounded, Tone.violet, 'تاسو غږ اورئ او تېروتنې یې سموئ.'),
            (Icons.school_rounded, Tone.leaf, 'مدیر یې ګوري او مني، بیا یې سمّاع زده کوي.'),
          ].indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
              child: Row(children: [Gem(icon, tone, size: 42), const SizedBox(width: 14), Expanded(child: Text(text, style: l.body))]),
            ),
        ]),
      ),
    ]);
  }
}
