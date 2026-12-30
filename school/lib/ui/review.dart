import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'charts.dart';
import 'kit.dart';
import 'look.dart';
import 'motion.dart';
import 'pieces.dart';
import 'scope.dart';
import 'words.dart';

/// What waits for a yes: all together, or person by person, and who else is
/// at it now.
class ReviewBody extends StatefulWidget {
  const ReviewBody({super.key});

  @override
  State<ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends State<ReviewBody> with Asks<ReviewBody, Queue> {
  late final Teacher _teacher = Scope.of(context).teacher;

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
  Future<Queue> fetch() async {
    if (_teacher.me == null) await _teacher.refresh();
    return _teacher.can('queue') ? await _teacher.room.queue() : Queue.of(await _teacher.room.people());
  }

  Future<void> _hear([Person? p]) async {
    await openPage<void>(context, JudgePage(person: p));
    unawaited(_teacher.refresh());
    if (mounted) await load();
  }

  Future<void> _all(Person p, bool yes) async {
    final n = digits(p.waiting.clips);
    final ok = yes
        ? await sure(context, 'د ${p.name} ټولې $n ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي. ښه به وي چې لږ تر لږه څو یې واورئ.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'د ${p.name} ټولې $n ټوټې رد کړئ؟', '${p.name} به یې بیا سمولای شي.', 'ټولې رد کړئ');
    if (!ok || !mounted) return;
    await judgeNow(context, _teacher, who: p.id, yes: yes);
    unawaited(_teacher.refresh());
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) => Loaded<Queue>(
        value: value,
        trouble: trouble,
        load: load,
        builder: (context, q) {
          final l = Look.of(context), some = q.people, all = _teacher.may(Right.people);
          final busy = [if (q.busy.isNotEmpty) _Busy(q.busy)];
          if (some.isEmpty) {
            return [
              ...busy,
              Nothing(Icons.done_all_rounded, Tone.leaf, busy.isEmpty ? 'ټول کار مو کتلی دی' : 'ستاسو لپاره نور څه نشته',
                  text: busy.isEmpty ? 'چې کارکوونکي څه واستوي، دلته به یې واورئ، ومنئ یا رد کړئ.' : 'پاتې ټوټې نور کتونکي ګوري. که یې پرېږدي، بېرته دلته راځي.'),
            ];
          }
          final n = q.clips, hours = q.hours;
          return [
            Press(
              key: const Key('hear-all'),
              onTap: _hear,
              deep: 0.02,
              child: Silk(
                colors: l.accent.silk,
                shape: Look.round(32),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${digits(n)} ټوټې', style: l.huge.copyWith(color: Colors.white)),
                        Text('${howLong(hours)} غږ ستاسو پرېکړې ته په تمه دی', style: l.body.copyWith(color: Colors.white)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 62,
                      height: 62,
                      decoration: ShapeDecoration(color: Colors.white, shape: Look.round(24)),
                      child: Icon(Icons.play_arrow_rounded, size: 40, color: l.accent.key),
                    ),
                  ]),
                ),
              ),
            ),
            if (busy.isNotEmpty) const SizedBox(height: 14),
            ...busy,
            const Part('د هر کس کار'),
            for (final p in some)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Leaf(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Face(p.name, on: p.on),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name, style: l.title),
                          Text('${digits(p.waiting.clips)} ټوټې · ${howLong(p.waiting.hours)} · ${whenWas(p.last)}', style: l.small),
                        ]),
                      ),
                      if (all) PopupMenuButton<bool>(
                        tooltip: 'نور',
                        icon: Icon(Icons.more_horiz_rounded, color: l.dim),
                        onSelected: (yes) => _all(p, yes),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: true, child: Text('ټولې ومنئ')),
                          PopupMenuItem(value: false, child: Text('ټولې رد کړئ')),
                        ],
                      ),
                    ]),
                    const SizedBox(height: 14),
                    Conditions(p.waiting),
                    const SizedBox(height: 14),
                    Cta('واورئ او پرېکړه وکړئ', key: Key('hear-${p.id}'), icon: Icons.headphones_rounded, kind: Kind.soft, tall: 50, onTap: () => _hear(p)),
                  ]),
                ),
              ),
          ];
        },
      );
}

/// Who else judges now. Their clips are given to nobody else.
class _Busy extends StatelessWidget {
  const _Busy(this.busy);
  final List<({String id, String name, int clips})> busy;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Leaf(
      key: const Key('busy'),
      round: 24,
      pad: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.groups_rounded, color: Tone.sky.word(l)),
          const SizedBox(width: 10),
          Expanded(child: Text('همدا اوس نور هم کتنه کوي', style: l.title)),
        ]),
        Text('د دوی ټوټې بل چا ته نه ورکول کېږي.', style: l.small),
        for (final b in busy)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Row(children: [
              Face(b.name, size: 34, fresh: true),
              const SizedBox(width: 11),
              Expanded(child: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.label)),
              Tag('${digits(b.clips)} ټوټې', icon: Icons.headphones_rounded, tone: Tone.sky),
            ]),
          ),
      ]),
    );
  }
}

/// In what condition some sounds are, in a few words.
class Conditions extends StatelessWidget {
  const Conditions(this.t, {super.key});
  final Told t;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in languages.entries)
          if ((t.langs[e.key] ?? 0) > 0) Tag('${e.value} ${howLong(t.langs[e.key]!)}', icon: Icons.translate_rounded),
        for (final e in t.kinds.entries) Tag(sources[e.key] ?? e.key, icon: sourceMark(e.key).$1, tone: sourceMark(e.key).$2),
        if (t.clean > 0) Tag('${digits(percent(t.clean, t.clips))}٪ پاک غږ', icon: Icons.graphic_eq_rounded, tone: Tone.leaf),
        if (t.noisy > 0) Tag('${digits(percent(t.noisy, t.clips))}٪ شور لري', icon: Icons.grain_rounded, tone: Tone.rose),
        if (t.same > t.clips * 0.8 && t.clips >= 5) const Tag('متن یې ډېر نه دی بدل کړی', icon: Icons.visibility_rounded, tone: Tone.amber),
      ]);
}

/// Somebody hears clip after clip and says yes or no: a card is thrown to the
/// right, or to the left. The server gives a few at a time, each to one judge
/// only; more come before the last one is heard.
class JudgePage extends StatefulWidget {
  const JudgePage({super.key, this.person});

  /// Only the work of one.
  final Person? person;

  @override
  State<JudgePage> createState() => _JudgePageState();
}

class _JudgePageState extends State<JudgePage> with OneByOne {
  /// What was said of each clip; it can be changed by going back.
  final _said = <String, bool>{};
  final _deck = GlobalKey<_DeckState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // What was not judged is for the others at once.
    if (teacher.can('queue')) Future.wait(_going.toList()).then((_) => teacher.room.free()).ignore();
    super.dispose();
  }

  /// So many at a time: the others get other ones.
  static const _some = 20;

  /// These, and those that still come.
  int get _all => pieces!.length + (teacher.can('queue') ? _more : 0);

  /// Answers on their way to the server.
  final _going = <Future<void>>{};
  bool _asking = false;

  /// A few more, before the last one is heard.
  Future<void> _refill() async {
    final all = pieces;
    if (all == null || _more == 0 || _asking || !teacher.can('queue') || all.where((p) => !_said.containsKey(p.id)).length > 5) return;
    _asking = true;
    try {
      final got = await teacher.room.review(who: widget.person?.id, n: _some);
      if (!mounted || pieces != all) return;
      final have = {for (final p in all) p.id};
      setState(() {
        final done = at >= all.length;
        all.addAll([for (final p in got.clips) if (!have.contains(p.id)) p]);
        _more = math.max(0, got.of - all.where((p) => !_said.containsKey(p.id)).length);
        if (done && at < all.length) unawaited(hear());
      });
    } on ClassError catch (_) {
      // The next answer asks again.
    } finally {
      _asking = false;
    }
  }

  Future<void> _load() async {
    setState(() {
      pieces = null;
      trouble = null;
    });
    try {
      final got = teacher.can('judge') ? await teacher.room.review(who: widget.person?.id, n: teacher.can('queue') ? _some : 60) : await teacher.room.clips(const ['waiting'], who: widget.person?.id, n: 200);
      if (!mounted) return;
      setState(() {
        pieces = got.clips;
        _more = math.max(0, got.of - got.clips.length);
        at = 0;
        _said.clear();
      });
      await hear();
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  /// So many wait behind these.
  int _more = 0;

  void _go(int to) {
    setState(() => at = to);
    unawaited(hear());
    if (to >= pieces!.length && _said.isNotEmpty) party(context);
  }

  /// The next one nothing was said of; those that were passed over come last.
  int get _after {
    final all = pieces!;
    for (var k = 1; k <= all.length; k++) {
      final i = (at + k) % all.length;
      if (!_said.containsKey(all[i].id)) return i;
    }
    return all.length;
  }

  String _why = '';

  /// Before the card flies: a no needs its reason.
  Future<bool> _ask(bool yes) async {
    if (yes) return true;
    final why = await askWhy(context, piece!.name);
    _why = why ?? '';
    return why != null;
  }

  /// The next clip comes at once; the answer goes to the server meanwhile.
  void _say(bool yes) {
    final p = piece;
    if (p == null) return;
    HapticFeedback.lightImpact();
    _said[p.id] = yes;
    late final Future<void> going;
    going = teacher.room.judge(ids: [p.id], yes: yes, note: yes ? '' : _why, seen: [p]).then((got) {
      if (!mounted) return;
      if (got.late.isNotEmpty) {
        // Somebody was faster: their word stands, and this clip is not ours.
        _takeOut(p);
        toast(context, tooLate(got.late.first), up: 84, icon: Icons.groups_rounded);
      }
      unawaited(_refill());
    }, onError: (Object e) {
      if (!mounted) return;
      setState(() {
        _said.remove(p.id);
        pieces!.add(p); // it comes again at the end
      });
      toast(context, '$e', up: 84, icon: Icons.error_outline_rounded);
    }).whenComplete(() => _going.remove(going));
    _going.add(going);
    _go(_after);
  }

  void _takeOut(Piece p) {
    final i = pieces!.indexWhere((o) => o.id == p.id);
    if (i < 0) return;
    setState(() {
      _said.remove(p.id);
      pieces!.removeAt(i);
      if (i < at) at--;
    });
  }

  Future<void> _mend() async {
    final p = piece;
    if (p == null) return;
    unawaited(sound.stop());
    final done = await openPage<bool>(context, CorrectPage(only: p, judging: true));
    if (done == true && mounted) {
      if (teacher.mended case final now? when now.id == p.id) pieces![at] = p.now(now);
      _said[p.id] = true;
      _go(_after);
      unawaited(_refill());
    }
  }

  Future<void> _rest(bool yes) async {
    final rest = [for (final p in pieces!.skip(at)) p.id];
    final n = digits(rest.length);
    final ok = yes
        ? await sure(context, 'ټولې پاتې $n ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'ټولې پاتې $n ټوټې رد کړئ؟', 'کارکوونکی یې بیا سمولای شي.', 'ټولې رد کړئ');
    if (!ok || !mounted) return;
    if (await judgeNow(context, teacher, ids: rest, yes: yes) && mounted) {
      for (final id in rest) {
        _said[id] = yes;
      }
      _go(pieces!.length);
      unawaited(_refill());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = piece;
    final keys = MediaQuery.sizeOf(context).width >= 760;
    void throw_(bool yes) => _deck.currentState?.decide(yes);
    return CallbackShortcuts(
      bindings: p == null
          ? const {}
          : {
              const SingleActivator(LogicalKeyboardKey.space): sound.toggle,
              const SingleActivator(LogicalKeyboardKey.enter): () => throw_(true),
              const SingleActivator(LogicalKeyboardKey.delete): () => throw_(false),
              const SingleActivator(LogicalKeyboardKey.backspace): () => throw_(false),
              const SingleActivator(LogicalKeyboardKey.keyE): _mend,
            },
      child: Focus(
        autofocus: true,
        child: Stage(
          widget.person?.name ?? 'کتنه',
          tone: Tone.coral,
          wide: 640,
          actions: [
            if (p != null && (teacher.me?.isOwner ?? false))
              PopupMenuButton<bool>(
                tooltip: 'نور',
                icon: Icon(Icons.more_vert_rounded, color: l.ink),
                onSelected: _rest,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: true, child: Text('ټولې پاتې ومنئ')),
                  PopupMenuItem(value: false, child: Text('ټولې پاتې رد کړئ')),
                ],
              ),
          ],
          foot: p == null
              ? null
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(flex: 4, child: Cta('رد', key: const Key('judge-no'), icon: Icons.close_rounded, kind: Kind.no, onTap: () => throw_(false))),
                    const SizedBox(width: 10),
                    Expanded(flex: 4, child: Cta('سم کړئ', icon: Icons.edit_rounded, kind: Kind.plain, onTap: _mend)),
                    const SizedBox(width: 10),
                    Expanded(flex: 5, child: Cta('ومنئ', key: const Key('judge-yes'), icon: Icons.check_rounded, kind: Kind.yes, onTap: () => throw_(true))),
                  ]),
                  if (keys) ...[const SizedBox(height: 8), Text('Space غږ  ·  Enter منل  ·  Delete ردول  ·  E سمول', textDirection: TextDirection.ltr, style: l.small)],
                ]),
          body: p == null
              ? _empty()
              : Column(children: [
                  const TopRoom(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Row(children: [
                      Dot(Icons.chevron_left_rounded, key: const Key('before'), tip: 'مخکینۍ ټوټه', size: 44, onTap: at > 0 ? () => _go(at - 1) : null),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(children: [
                          Text('ټوټه ${digits(at + 1)} له ${digits(_all)}', style: l.label),
                          const SizedBox(height: 5),
                          Meter(_said.length / _all, tall: 6, tone: Tone.coral),
                        ]),
                      ),
                      const SizedBox(width: 14),
                      Dot(Icons.chevron_right_rounded, key: const Key('after'), tip: 'بله ټوټه', size: 44, onTap: at + 1 < pieces!.length ? () => _go(at + 1) : null),
                    ]),
                  ),
                  Expanded(
                    child: Deck(
                      key: _deck,
                      ask: _ask,
                      gone: _say,
                      id: '${p.id}-$at',
                      next: at + 1 < pieces!.length ? const SizedBox() : null,
                      child: _card(context, p),
                    ),
                  ),
                ]),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, Piece p) {
    final l = Look.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.person == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              Face(p.name, size: 38),
              const SizedBox(width: 11),
              Expanded(child: Text(p.name, style: l.title)),
              if (p.sent != null) Text(whenWas(p.sent), style: l.small),
            ]),
          ),
        listen,
        Notice(trouble, again: hear),
        const SizedBox(height: 14),
        Marked(p.raw ?? p.draft, p.draft, lang: p.lang, sound: sound, said: said, seconds: p.seconds),
        const SizedBox(height: 6),
        if (p.change == 0)
          Text('کارکوونکي د سمّاع متن نه دی بدل کړی.', style: l.small)
        else
          Text('سمّاع لیکلي وو: ${p.draft}', textDirection: way(p.lang), style: l.small.copyWith(fontSize: 14)),
        const SizedBox(height: 14),
        Marks(p),
        if (_said[p.id] case final yes?)
          Padding(padding: const EdgeInsets.only(top: 12), child: Notice(yes ? 'دا مو مخکې منلې ده.' : 'دا مو مخکې رد کړې ده.', tone: yes ? Tone.leaf : Tone.rose)),
      ]),
    );
  }

  Widget _empty() {
    if (trouble != null) return Alone(Notice(trouble, again: _load));
    if (pieces == null) return const Alone(Waiting(rows: 2));
    final yes = _said.values.where((v) => v).length;
    if (_asking) return const Alone(Waiting(rows: 2));
    return Alone(
      Nothing(
        Icons.celebration_rounded,
        Tone.leaf,
        _more > 0 ? 'دا برخه مو وکتله' : widget.person == null ? 'ټول کار مو وکوت' : 'د ${widget.person!.name} کار مو ټول وکوت',
        text: '${digits(yes)} ومنل شوې، ${digits(_said.length - yes)} رد شوې.',
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_more > 0) ...[
            Cta('نورې ټوټې: ${digits(_more)}', key: const Key('more'), icon: Icons.headphones_rounded, onTap: _load),
            const SizedBox(height: 10),
          ],
          if (pieces!.isNotEmpty) ...[
            Cta('وروستۍ ټوټه بیا وګورئ', key: const Key('again'), icon: Icons.undo_rounded, kind: Kind.soft, onTap: () => _go(pieces!.length - 1)),
            const SizedBox(height: 10),
          ],
          Cta('بېرته', kind: Kind.plain, onTap: () => Navigator.of(context).pop()),
        ]),
      ),
    );
  }
}

/// A card that can be thrown away: to the right is yes, to the left is no.
class Deck extends StatefulWidget {
  const Deck({super.key, required this.child, required this.next, required this.id, required this.ask, required this.gone});

  final Widget child;

  /// There is one more behind it.
  final Widget? next;

  /// Another one, another card.
  final String id;

  /// Before it flies. False: it comes back.
  final Future<bool> Function(bool yes) ask;
  final void Function(bool yes) gone;

  @override
  State<Deck> createState() => _DeckState();
}

class _DeckState extends State<Deck> with TickerProviderStateMixin {
  late final _x = AnimationController.unbounded(vsync: this);
  late final _come = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  bool _busy = false;
  double _wide = 400;

  @override
  void didUpdateWidget(Deck old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _x.value = 0;
      if (Look.of(context).motion) _come.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _x.dispose();
    _come.dispose();
    super.dispose();
  }

  void _back([double speed = 0]) => _x.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 320, damping: 24), _x.value, 0, speed));

  Future<void> decide(bool yes, [double speed = 0]) async {
    if (_busy) return;
    _busy = true;
    if (!yes) _back();
    final go = await widget.ask(yes);
    if (!mounted) return;
    if (go && Look.of(context).motion) {
      final to = (yes ? 1 : -1) * (_wide * 1.35);
      final left = (to - _x.value).abs() / (_wide * 1.35);
      await _x.animateTo(to, duration: Duration(milliseconds: (90 + 210 * left).round()), curve: speed.abs() > 600 ? Curves.easeOut : Curves.easeInCubic);
    }
    _busy = false;
    if (!mounted) return;
    go ? widget.gone(yes) : _back();
  }

  void _let(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (_x.value.abs() > _wide * 0.3 || (v.abs() > 900 && v.sign == _x.value.sign)) {
      decide(_x.value > 0, v);
    } else {
      _back(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return LayoutBuilder(builder: (context, box) {
      _wide = box.maxWidth;
      return AnimatedBuilder(
        animation: Listenable.merge([_x, _come]),
        child: widget.child,
        builder: (context, child) {
          final part = (_x.value / (_wide * 0.3)).clamp(-1.0, 1.0), come = Curves.easeOutBack.transform(_come.value);
          Widget behind(double k, double fade) => Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16 + 16 * k, 0, 16 + 16 * k, 0),
                  child: Transform.translate(
                    offset: Offset(0, 10 * k),
                    child: DecoratedBox(decoration: ShapeDecoration(color: Color.alphaBlend(l.key.withValues(alpha: fade), l.card), shape: Look.round(32), shadows: l.shade(null, 0.5))),
                  ),
                ),
              );
          return Stack(clipBehavior: Clip.none, children: [
            if (widget.next != null) ...[behind(2 - part.abs() * 0.8, 0.10), behind(1 - part.abs() * 0.8, 0.05)],
            Positioned.fill(
              child: Transform.translate(
                offset: Offset(_x.value, _x.value.abs() * 0.05 + 14 * (1 - come)),
                child: Transform.rotate(
                  angle: _x.value / _wide * 0.16,
                  alignment: Alignment.bottomCenter,
                  child: Transform.scale(
                    scale: 0.95 + 0.05 * come,
                    child: GestureDetector(
                      onHorizontalDragUpdate: _busy ? null : (d) => _x.value += d.primaryDelta ?? 0,
                      onHorizontalDragEnd: _busy ? null : _let,
                      onHorizontalDragCancel: _back,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Stack(fit: StackFit.expand, children: [
                          Leaf(
                            round: 32,
                            pad: EdgeInsets.zero,
                            edge: part.abs() < 0.05 ? null : (part > 0 ? l.yes : l.no).withValues(alpha: part.abs()),
                            child: child!,
                          ),
                          for (final yes in [true, false])
                            Positioned(
                              top: 22,
                              left: yes ? 22 : null,
                              right: yes ? null : 22,
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: math.max(0.0, yes ? part : -part),
                                  child: Transform.rotate(
                                    angle: yes ? -0.2 : 0.2,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                                      decoration: ShapeDecoration(color: yes ? const Color(0xFF14783F) : const Color(0xFFC92A3A), shape: Look.round(18)),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        Icon(yes ? Icons.check_rounded : Icons.close_rounded, color: Colors.white, size: 26),
                                        const SizedBox(width: 8),
                                        Text(yes ? 'منل' : 'رد', style: l.head.copyWith(color: Colors.white)),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        },
      );
    });
  }
}

/// How somebody's work was judged, as numbers that open their clips.
class Tally extends StatelessWidget {
  const Tally({super.key, required this.waiting, required this.yes, required this.no, required this.onTap});
  final Told waiting;
  final Told yes;
  final Told no;
  final void Function(String state) onTap;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Grid(least: 104, gap: 12, children: [
      for (final (state, name, t) in [('yes', 'منل شوي', yes), ('waiting', 'په تمه', waiting), ('no', 'رد شوي', no)])
        Stat(stateMark(state).$2, stateMark(state).$3, name, Count(t.clips.toDouble(), write: (v) => digits(v.round()), style: l.huge),
            key: Key('tally-$state'), more: howLong(t.hours), onTap: () => onTap(state)),
    ]);
  }
}
