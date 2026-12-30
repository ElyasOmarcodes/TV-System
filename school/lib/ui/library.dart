import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import 'kit.dart';
import 'lit.dart';
import 'look.dart';
import 'motion.dart';
import 'pieces.dart';
import 'player.dart';
import 'words.dart';

/// Every clip there is: look for words, choose, listen, and change many at
/// once. Who is not the owner sees their own.
class LibraryBody extends StatefulWidget {
  const LibraryBody({super.key, this.start = const Search(), this.pad = 0});
  final Search start;
  final double pad;

  @override
  State<LibraryBody> createState() => _LibraryBodyState();
}

const _about = {
  'clean': ('پاک غږ', Icons.graphic_eq_rounded),
  'noisy': ('شور لري', Icons.grain_rounded),
  'changed': ('متن یې سم شوی', Icons.edit_rounded),
  'same': ('متن یې نه دی بدل', Icons.horizontal_rule_rounded),
  'much': ('ډېر بدل شوی', Icons.auto_fix_high_rounded),
  'learnt': ('په روزنه کې', Icons.school_rounded),
  'fresh': ('لا نه دی روزل شوی', Icons.fiber_new_rounded),
};
const _sorts = {'new': 'نوي لومړی', 'old': 'زاړه لومړی', 'long': 'اوږده لومړی', 'short': 'لنډ لومړی', 'changed': 'ډېر بدل شوي', 'noisy': 'ډېر شور لرونکي'};

class _LibraryBodyState extends State<LibraryBody> with OneByOne {
  late final _words = TextEditingController(text: widget.start.words);
  late List<String> _states = widget.start.states;
  late String _lang = widget.start.lang, _kind = widget.start.kind, _cond = widget.start.about, _sort = widget.start.sort;
  int _of = 0;
  double _hours = 0;
  String? _on;
  int _turn = 0;
  bool _more = false;
  Timer? _typing;
  final _chosen = <String>{};

  /// The packages these clips are in, and the one that is shown.
  List<Pack> _packs = const [];
  late String _pack = widget.start.pack;

  static const _every = ['waiting', 'yes', 'no'];

  Search get _search => Search(states: _states, who: widget.start.who ?? teacher.everybody, words: _words.text, lang: _lang, kind: _kind, about: _cond, sort: _sort, by: widget.start.by, pack: _pack);

  /// Whose work is shown is told, and many can be judged at once.
  bool get _all => teacher.may(Right.people);
  bool get _judges => _all && teacher.may(Right.judge);
  int get _filters => [_lang, _kind, _cond, _sort].where((s) => s.isNotEmpty).length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _words.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (more && _more) return;
    _more = true;
    final turn = more ? _turn : ++_turn;
    if (!more) {
      setState(() {
        trouble = null;
        _chosen.clear();
      });
    }
    try {
      final got = await teacher.room.find(_search, first: more ? pieces!.length : 0);
      if (!mounted || turn != _turn) return;
      setState(() {
        pieces = more ? [...pieces!, ...got.clips] : got.clips;
        _of = got.of;
        _hours = got.hours;
        if (!more) _packs = got.packs;
      });
    } on ClassError catch (e) {
      if (mounted && turn == _turn) setState(() => trouble = e.message);
    } finally {
      _more = false;
    }
  }

  void _typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), _load);
    setState(() {});
  }

  Future<void> _play(int i) async {
    if (_on == pieces![i].id && !hearing) return sound.toggle();
    _on = pieces![i].id;
    at = i;
    await hear(play: true);
  }

  Future<void> _open(Piece p) async {
    if (_chosen.isNotEmpty) return _choose(p);
    unawaited(sound.stop());
    if (await showPiece(context, p) && mounted) {
      unawaited(teacher.refresh());
      await _load();
    }
  }

  void _choose(Piece p) {
    if (!_judges) return;
    setState(() => _chosen.contains(p.id) ? _chosen.remove(p.id) : _chosen.add(p.id));
  }

  Future<void> _many(String what) async {
    final ids = _chosen.toList(), n = digits(ids.length);
    if (what == 'drop' && !await sure(context, '$n ټوټې پاکې کړئ؟', 'غږ او متن یې د تل لپاره پاکېږي.', 'پاکې یې کړئ')) return;
    if (!mounted) return;
    final why = what == 'no' ? await askWhy(context, 'کارکوونکی') : '';
    if (why == null || !mounted) return;
    ({int clips, List<Late> late})? got;
    final ok = await attempt(context, () async => what == 'drop' ? await teacher.room.leaveMany(ids) : got = await teacher.room.judge(ids: ids, yes: what == 'yes', note: why));
    if (!ok || !mounted) return;
    final late = got?.late.length ?? 0;
    toast(context, what == 'drop' ? '$n ټوټې پاکې شوې.' : '${late == 0 ? n : digits(got!.clips)} ټوټې ${what == 'yes' ? 'ومنل شوې' : 'رد شوې'}.${late == 0 ? '' : ' ${digits(late)} نورې بل کتونکی ګوري یا یې کتلې دي؛ هغه پاتې شوې.'}', icon: Icons.done_all_rounded);
    unawaited(teacher.refresh());
    await _load();
  }

  Future<void> _filter() async {
    await choose<void>(
      context,
      title: 'یوازې هغه چې غواړئ',
      of: (context) => [
        StatefulBuilder(builder: (context, again) {
          final l = Look.of(context);
          Widget part(String name, Iterable<(String, String, IconData?)> of, String now, void Function(String) set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 8), child: Text(name, style: l.label)),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (k, text, icon) in of) Chip2(text, icon: icon, on: now == k, onTap: () => again(() => set(now == k ? '' : k))),
                ]),
                const SizedBox(height: 12),
              ]);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            part('ژبه', [for (final e in languages.entries) (e.key, e.value, null)], _lang, (v) => _lang = v),
            part('سرچینه', [for (final e in sources.entries) (e.key, e.value, sourceMark(e.key).$1)], _kind, (v) => _kind = v),
            part('حالت', [for (final e in _about.entries) (e.key, e.value.$1, e.value.$2)], _cond, (v) => _cond = v),
            part('ترتیب', [for (final e in _sorts.entries) (e.key, e.value, null)], _sort, (v) => _sort = v),
          ]);
        }),
        Row(children: [
          Expanded(
            child: Cta('پاک یې کړئ', kind: Kind.plain, onTap: () {
              _lang = _kind = _cond = _sort = '';
              Navigator.pop(context);
            }),
          ),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: Cta('وښایئ', icon: Icons.check_rounded, onTap: () => Navigator.pop(context))),
        ]),
      ],
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), list = pieces;
    return LayoutBuilder(builder: (context, box) {
      final side = box.maxWidth > 812 ? (box.maxWidth - 780) / 2 : 16.0;
      return Stack(children: [
        RefreshIndicator(
          onRefresh: _load,
          edgeOffset: topOf(context),
          child: Builder(
            builder: (context) => ListView.builder(
              padding: EdgeInsets.fromLTRB(side, topOf(context), side, under(context) + widget.pad + (_chosen.isEmpty ? 0 : 90)),
              itemCount: 1 + (list == null || list.isEmpty ? 1 : list.length + (list.length < _of ? 1 : 0)),
              itemBuilder: (context, i) {
                if (i == 0) return _top(context, l);
                if (list == null) return trouble == null ? const Waiting() : Notice(trouble, again: _load);
                if (list.isEmpty) return const Nothing(Icons.search_off_rounded, Tone.sky, 'دلته څه نشته', text: 'بله کلمه وپلټئ، یا پورته بل حالت وټاکئ.');
                if (i > list.length) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => _load(more: true));
                  return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
                }
                return Rise(i > 12 ? 0 : i, key: ValueKey('$_turn-${list[i - 1].id}'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_newFile(i - 1)) _file(l, list[i - 1], first: i == 1),
                  _on == list[i - 1].id ? ListenableBuilder(listenable: sound, builder: (context, _) => _row(context, l, i - 1, list[i - 1])) : _row(context, l, i - 1, list[i - 1]),
                ]));
              },
            ),
          ),
        ),
        if (_chosen.isNotEmpty)
          Positioned(
            left: side,
            right: side,
            bottom: under(context) + widget.pad - 8,
            child: Rise(
              0,
              child: Leaf(
                pad: const EdgeInsets.fromLTRB(10, 10, 16, 10),
                child: Row(children: [
                  Expanded(child: Text('${digits(_chosen.length)} ټاکل شوې', style: l.title)),
                  Dot(Icons.check_rounded, tip: 'ومنئ', ground: l.yes.withValues(alpha: 0.14), color: l.yes, onTap: () => _many('yes')),
                  const SizedBox(width: 8),
                  Dot(Icons.close_rounded, tip: 'رد کړئ', ground: l.no.withValues(alpha: 0.12), color: l.no, onTap: () => _many('no')),
                  const SizedBox(width: 8),
                  if (teacher.can('leave') && (teacher.me?.isOwner ?? false)) ...[Dot(Icons.delete_outline_rounded, tip: 'پاکې یې کړئ', ground: l.sunk, onTap: () => _many('drop')), const SizedBox(width: 8)],
                  Dot(Icons.deselect_rounded, tip: 'هېڅ', ground: l.sunk, onTap: () => setState(_chosen.clear)),
                ]),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _top(BuildContext context, Look l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (teacher.can('find')) ...[
          Row(children: [
            Expanded(
              child: DecoratedBox(
                decoration: ShapeDecoration(color: l.card, shape: Look.round(22), shadows: l.shade(null, 0.7)),
                child: TextField(
                  key: const Key('search'),
                  controller: _words,
                  onChanged: _typed,
                  style: l.body,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: _all ? 'کلمه، نوم یا سرلیک وپلټئ' : 'کلمه وپلټئ',
                    fillColor: Colors.transparent,
                    prefixIcon: Icon(Icons.search_rounded, color: l.dim),
                    suffixIcon: _words.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'پاک',
                            icon: Icon(Icons.close_rounded, size: 20, color: l.dim),
                            onPressed: () {
                              _words.clear();
                              _load();
                            },
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Dot(Icons.tune_rounded, key: const Key('filter'), tip: 'فلټر', size: 52, badge: _filters, onTap: _filter),
          ]),
          const SizedBox(height: 12),
        ],
        if (widget.start.pack.isEmpty) ...[
          Pick<String>(
            value: _states.length > 1 ? '' : _states.first,
            of: const {'': ('ټول', null), 'yes': ('منل شوي', null), 'waiting': ('په تمه', null), 'no': ('رد شوي', null)},
            onPick: (v) {
              _states = v.isEmpty ? _every : [v];
              if (!_states.contains('yes')) _pack = '';
              _load();
            },
          ),
          // What was sent to a training stands apart from what comes next.
          if (_states.contains('yes') && _packs.any((k) => k.id != 'next'))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(children: [
                  for (final k in _packs)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Chip2('${k.id == 'next' ? 'راتلونکې بسته' : packName(k.n)} · ${digits(k.clips)}',
                          key: Key('pack-${k.n}'), icon: k.id == 'next' ? Icons.inbox_rounded : Icons.inventory_2_rounded, tone: k.id == 'next' ? Tone.leaf : Tone.violet, on: _pack == k.id, onTap: () {
                        _pack = _pack == k.id ? '' : k.id;
                        _load();
                      }),
                    ),
                ]),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 10),
          child: Text(pieces == null ? '…' : '${digits(_of)} ټوټې · ${howLong(_hours)}', style: l.small.copyWith(fontSize: 14.5)),
        ),
        if (trouble != null && pieces != null) Notice(trouble, again: _load),
      ]);

  /// Whether another file begins here; only where the list is by time.
  bool _newFile(int i) {
    final p = pieces![i];
    if (p.kind != 'file' || !const ['', 'new', 'old'].contains(_sort)) return i > 0 && pieces![i - 1].kind == 'file' && const ['', 'new', 'old'].contains(_sort);
    return i == 0 || pieces![i - 1].kind != 'file' || pieces![i - 1].title != p.title || pieces![i - 1].who != p.who;
  }

  Widget _file(Look l, Piece p, {required bool first}) {
    final (icon, tone) = sourceMark(p.kind);
    return Padding(
      padding: EdgeInsets.fromLTRB(6, first ? 2 : 18, 6, 10),
      child: Row(children: [
        Icon(icon, size: 19, color: tone.word(l)),
        const SizedBox(width: 8),
        Flexible(child: Text(p.kind == 'file' ? p.title : p.source, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.label)),
        const SizedBox(width: 12),
        Expanded(child: Divider(color: l.line)),
      ]),
    );
  }

  /// All of it while it is heard, with the word that is said in its colour.
  Widget _text(Look l, Piece p, TextRange? now) {
    final text = p.text ?? p.draft, on = _on == p.id;
    return Text.rich(
      now == null || now.end > text.length
          ? TextSpan(text: text)
          : TextSpan(children: [TextSpan(text: now.textBefore(text)), TextSpan(text: now.textInside(text), style: TextStyle(color: l.onKey)), TextSpan(text: now.textAfter(text))]),
      maxLines: on ? null : 3,
      overflow: on ? null : TextOverflow.ellipsis,
      textDirection: way(p.lang),
      style: l.body.copyWith(fontSize: 16, height: 1.75),
    );
  }

  Widget _row(BuildContext context, Look l, int i, Piece p) {
    final on = _on == p.id, picked = _chosen.contains(p.id), owner = _all;
    final busy = p.state == 'waiting' && p.busy?.id != teacher.me?.id ? p.busy : null;
    final (name, icon, tone) = stateMark(p.state);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Leaf(
        round: 24,
        pad: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        edge: picked ? l.key : (on ? l.key.withValues(alpha: 0.35) : null),
        onTap: () => _open(p),
        onLongPress: _judges ? () => _choose(p) : null,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PlayKey(size: 46, playing: on && sound.playing, loading: on && hearing, tone: on ? null : sourceMark(p.kind).$2, onTap: () => _play(i)),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (on)
                Lit(sound: sound, said: said, seconds: p.seconds, text: p.text ?? p.draft, builder: (context, now) => _text(l, p, now))
              else
                _text(l, p, null),
              const SizedBox(height: 4),
              Row(children: [
                Icon(busy != null ? Icons.headphones_rounded : icon, size: 16, color: tone.word(l), semanticLabel: name),
                const SizedBox(width: 5),
                Expanded(
                  child: Text([if (busy != null) '${busy.name} یې ګوري', if (owner) p.name, '${digits(p.seconds.round())} ث', languages[p.lang], if (p.sent != null) whenWas(p.sent)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small),
                ),
              ]),
              if (on) Padding(padding: const EdgeInsets.only(top: 8), child: ValueListenableBuilder(valueListenable: sound.where, builder: (context, v, _) => Meter(v, tall: 4))),
              if (p.note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('مدیر: ${p.note}', style: l.small.copyWith(color: l.no, fontWeight: FontWeight.w500))),
            ]),
          ),
          if (picked) Icon(Icons.check_circle_rounded, color: l.key),
        ]),
      ),
    );
  }
}

/// The library as a page of its own.
class LibraryPage extends StatelessWidget {
  const LibraryPage(this.title, {super.key, this.start = const Search()});
  final String title;
  final Search start;

  @override
  Widget build(BuildContext context) => Stage(title, tone: Tone.leaf, icon: Icons.library_music_rounded, wide: double.infinity, body: LibraryBody(start: start));
}
