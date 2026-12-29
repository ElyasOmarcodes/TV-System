import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/teacher.dart';
import 'kit.dart';
import 'look.dart';
import 'scope.dart';
import 'words.dart';

/// Sounds of clips, fetched before they are needed.
class _Sounds {
  _Sounds(this.room);
  final ClassRoom room;
  final _have = <String, Future<Uint8List>>{};

  Future<Uint8List> of(String id) => _have.putIfAbsent(id, () => room.hear(id)..ignore());

  void soon(Iterable<Piece> next) {
    for (final p in next) {
      of(p.id);
    }
  }

  bool has(String id) => _have.containsKey(id);
  void forget(String id) => _have.remove(id);
}

/// What the pages of clips share: one after another, and its sound.
mixin _OneByOne<T extends StatefulWidget> on State<T> {
  late final Teacher teacher = Scope.of(context).teacher;
  late final sound = ClipSound(enabled: Scope.of(context).sound);
  late final _sounds = _Sounds(teacher.room);

  List<Piece>? pieces;
  int at = 0;
  String? trouble;
  bool hearing = false;

  /// The sound of the clip that is shown.
  Uint8List? flac;

  Piece? get piece => pieces == null || at >= pieces!.length ? null : pieces![at];

  @override
  void dispose() {
    sound.dispose();
    super.dispose();
  }

  Future<void> hear({bool play = true}) async {
    final p = piece;
    if (p == null) return sound.stop();
    setState(() {
      hearing = true;
      trouble = null;
      flac = null;
    });
    unawaited(sound.stop());
    try {
      final got = await _sounds.of(p.id);
      if (!mounted || piece?.id != p.id) return;
      setState(() {
        hearing = false;
        flac = got;
      });
      await sound.open(got, play: play);
      _sounds.soon(pieces!.skip(at + 1).take(3));
    } on ClassError catch (e) {
      _sounds.forget(p.id);
      if (mounted && piece?.id == p.id) {
        setState(() {
          hearing = false;
          trouble = e.message;
        });
      }
    }
  }
}

TextDirection _way(String lang) => lang == 'en' ? TextDirection.ltr : TextDirection.rtl;

/// Writes down what is heard, clip after clip. With [only] it is one clip,
/// to be mended.
class CorrectPage extends StatefulWidget {
  const CorrectPage({super.key, this.only});

  final Piece? only;

  @override
  State<CorrectPage> createState() => _CorrectPageState();
}

class _CorrectPageState extends State<CorrectPage> with _OneByOne {
  final _text = TextEditingController();
  String _lang = 'ps';
  int _of = 0;
  int _done = 0;
  bool _busy = false;

  /// Left out, but for a moment it can be brought back.
  Piece? _left;
  Timer? _leaving;

  @override
  void initState() {
    super.initState();
    if (widget.only case final p?) {
      pieces = [p];
      _of = 1;
      _show();
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _leaveNow();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      pieces = null;
      trouble = null;
    });
    try {
      final got = await teacher.room.clips(const ['open']);
      if (!mounted) return;
      setState(() {
        pieces = [for (final p in got.clips) if (p.id != _left?.id) p];
        _of = got.of - (_left == null ? 0 : 1);
        at = 0;
      });
      _show();
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  void _show({bool play = true}) {
    final p = piece;
    _text.text = p == null ? '' : p.text ?? p.draft;
    if (p != null) _lang = p.lang;
    trouble = null;
    unawaited(hear(play: play));
    if (mounted) setState(() {});
  }

  void _next() {
    if (widget.only != null) return Navigator.of(context).pop(true);
    _sounds.forget(pieces![at].id);
    pieces!.removeAt(at);
    _of--;
    if (pieces!.isEmpty && _of > 0) {
      _load();
    } else {
      _show();
    }
  }

  Future<void> _send() async {
    final p = piece;
    if (p == null || _busy) return;
    setState(() {
      _busy = true;
      trouble = null;
    });
    try {
      await teacher.room.write(p.id, _text.text, _lang);
      if (!mounted) return;
      _busy = false;
      _done++;
      _next();
    } on ClassError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          trouble = e.message;
        });
      }
    }
  }

  void _leave() {
    final p = piece;
    if (p == null || _busy) return;
    _leaveNow();
    _left = p;
    _leaving = Timer(const Duration(seconds: 5), _leaveNow);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('دا ټوټه پرېښودل شوه.'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(label: 'بېرته یې راوله', onPressed: _bringBack),
      ));
    if (widget.only != null) {
      _leaveNow();
      return Navigator.of(context).pop(true);
    }
    _next();
  }

  void _bringBack() {
    final p = _left;
    if (p == null || !mounted) return;
    _leaving?.cancel();
    _left = null;
    (pieces ??= []).insert(at = 0, p);
    _of++;
    _show();
  }

  void _leaveNow() {
    _leaving?.cancel();
    final p = _left;
    _left = null;
    if (p != null) unawaited(teacher.room.leaveOut(p.id).then((_) {}, onError: (_) {})); // it comes again next time
  }

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final p = piece;
    final keys = MediaQuery.sizeOf(context).width >= 760;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
        const SingleActivator(LogicalKeyboardKey.space, control: true): sound.toggle,
      },
      child: Focus(
        autofocus: true,
        child: Sheet(
          widget.only != null || p == null ? 'متن سمول' : '${digits(_of)} ټوټې پاتې',
          actions: [
            if (_done > 0) Padding(padding: const EdgeInsetsDirectional.only(end: 16), child: Center(child: Stamp('${digits(_done)} ولېږل شوې', color: c.yes))),
          ],
          foot: p == null
              ? null
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(flex: 2, child: KeyButton('پرېږدئ', key: const Key('clip-skip'), icon: Icons.delete_outline_rounded, kind: KeyKind.plain, onPressed: _busy ? null : _leave)),
                    const SizedBox(width: 10),
                    Expanded(flex: 4, child: KeyButton('سم دی، ولېږئ', key: const Key('clip-send'), icon: Icons.check_rounded, busy: _busy, onPressed: _send)),
                  ]),
                  if (keys) ...[const SizedBox(height: 6), Text('Ctrl + Space غږ  ·  Ctrl + Enter لېږل', textDirection: TextDirection.ltr, style: Look.text(14, color: c.dim))],
                ]),
          body: p == null
              ? _empty()
              : ListView(padding: const EdgeInsets.fromLTRB(14, 16, 14, 18), children: [
                  Tape(sound, seconds: p.seconds, flac: flac, loading: hearing),
                  Notice(p.note == null ? null : 'مدیر ویلي: ${p.note}', good: true),
                  const Heading('هر څه چې اورئ، هماغه ولیکئ'),
                  Leaf(
                    padding: EdgeInsets.zero,
                    child: Lined(
                      ltr: _lang == 'en',
                      child: TextField(
                        key: const Key('clip-text'),
                        controller: _text,
                        minLines: 4,
                        maxLines: null,
                        textDirection: _way(_lang),
                        style: Lined.style.copyWith(color: c.ink),
                        strutStyle: Lined.strut,
                        autocorrect: false,
                        // The paper is the field.
                        decoration: InputDecoration(
                          hintText: 'دلته ولیکئ…',
                          hintStyle: Lined.style.copyWith(color: c.dim),
                          filled: false,
                          isCollapsed: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('عددونه په کلمو ولیکئ: «شل»، نه «۲۰».', style: Look.text(15.5, color: c.dim)),
                  const SizedBox(height: 12),
                  LanguageChoice(_lang, onChanged: (v) => setState(() => _lang = v)),
                  Notice(trouble, again: _sounds.has(p.id) ? null : hear),
                ]),
        ),
      ),
    );
  }

  Widget _empty() {
    if (trouble != null) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Notice(trouble, again: _load)));
    if (pieces == null) return const Center(child: CircularProgressIndicator());
    return Nothing(
      Icons.task_alt_rounded,
      _done > 0 ? 'مننه! ټولې ټوټې مو سمې کړې' : 'اوس د سمولو څه نشته',
      text: _done > 0 ? '${digits(_done)} ټوټې مدیر ته ولاړې. هغه یې ګوري او مني یې.' : 'غږ ثبت کړئ، فایل راوړئ، یا د راډیو غږونه وغواړئ.',
      action: KeyButton('بېرته', kind: KeyKind.plain, onPressed: () => Navigator.of(context).pop(true)),
    );
  }
}

/// Why a text is sent back.
const _reasons = ['متن سم نه دی', 'ځینې کلمې پاتې دي', 'غږ ښه نه اورېدل کېږي', 'ژبه غلطه ټاکل شوې'];

/// The owner hears what [person] sent, clip after clip, and says yes or no.
class JudgePage extends StatefulWidget {
  const JudgePage(this.person, {super.key});

  final Person person;

  @override
  State<JudgePage> createState() => _JudgePageState();
}

class _JudgePageState extends State<JudgePage> with _OneByOne {
  /// What was said of each clip; it can be changed by going back.
  final _said = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      pieces = null;
      trouble = null;
    });
    try {
      final got = await teacher.room.clips(const ['waiting'], who: widget.person.id, n: 200);
      if (!mounted) return;
      setState(() {
        pieces = got.clips;
        at = 0;
        _said.clear();
      });
      await hear();
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  void _go(int to) {
    setState(() => at = to);
    unawaited(hear());
  }

  /// The next clip comes at once; the answer goes to the server meanwhile.
  void _say(bool yes, [String note = '']) {
    final p = piece;
    if (p == null) return;
    _said[p.id] = yes;
    unawaited(teacher.room.judge(ids: [p.id], yes: yes, note: note).then((_) {}, onError: (Object e) {
      if (!mounted) return;
      setState(() {
        _said.remove(p.id);
        pieces!.add(p); // it comes again at the end
      });
      toast(context, '$e');
    }));
    _go(at + 1);
  }

  Future<void> _no() async {
    final why = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('ولې یې ردوئ؟', style: Look.title(18, color: Look.of(context).ink)),
            Text('${widget.person.name} به ستاسو ځواب وویني او بیا یې سمولای شي.', style: Look.text(16, color: Look.of(context).dim)),
            const SizedBox(height: 14),
            for (final r in _reasons) ...[KeyButton(r, kind: KeyKind.plain, onPressed: () => Navigator.pop(context, r)), const SizedBox(height: 8)],
            TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('بې دلیله یې رد کړئ')),
          ]),
        ),
      ),
    );
    if (why != null && mounted) _say(false, why);
  }

  Future<void> _mend() async {
    final p = piece;
    if (p == null) return;
    unawaited(sound.stop());
    final done = await openPage<bool>(context, CorrectPage(only: p));
    if (done == true && mounted) {
      _said[p.id] = true;
      _go(at + 1);
    }
  }

  Future<void> _rest(bool yes) async {
    final rest = [for (final p in pieces!.skip(at)) p.id];
    final n = digits(rest.length);
    final ok = yes
        ? await sure(context, 'ټولې پاتې $n ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'ټولې پاتې $n ټوټې رد کړئ؟', 'کارکوونکی یې بیا سمولای شي.', 'ټولې رد کړئ');
    if (!ok || !mounted) return;
    if (await attempt(context, () => teacher.room.judge(ids: rest, yes: yes)) && mounted) {
      for (final id in rest) {
        _said[id] = yes;
      }
      _go(pieces!.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final p = piece;
    final keys = MediaQuery.sizeOf(context).width >= 760;
    return CallbackShortcuts(
      bindings: p == null
          ? const {}
          : {
              const SingleActivator(LogicalKeyboardKey.space): sound.toggle,
              const SingleActivator(LogicalKeyboardKey.enter): () => _say(true),
              const SingleActivator(LogicalKeyboardKey.delete): _no,
              const SingleActivator(LogicalKeyboardKey.backspace): _no,
            },
      child: Focus(
        autofocus: true,
        child: Sheet(
          p == null ? widget.person.name : '${widget.person.name}: ${digits(at + 1)} له ${digits(pieces!.length)}',
          actions: [
            if (at > 0) IconButton(tooltip: 'مخکینۍ ټوټه', onPressed: () => _go(at - 1), icon: const Icon(Icons.undo_rounded)),
            if (p != null)
              PopupMenuButton<bool>(
                tooltip: 'نور',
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
                    Expanded(flex: 4, child: KeyButton('رد', key: const Key('judge-no'), icon: Icons.close_rounded, kind: KeyKind.no, tall: 56, onPressed: _no)),
                    const SizedBox(width: 8),
                    Expanded(flex: 5, child: KeyButton('سم کړئ', icon: Icons.edit_rounded, kind: KeyKind.plain, tall: 56, onPressed: _mend)),
                    const SizedBox(width: 8),
                    Expanded(flex: 6, child: KeyButton('ومنئ', key: const Key('judge-yes'), icon: Icons.check_rounded, kind: KeyKind.yes, tall: 56, onPressed: () => _say(true))),
                  ]),
                  if (keys) ...[const SizedBox(height: 6), Text('Space غږ  ·  Enter منل  ·  Delete ردول', textDirection: TextDirection.ltr, style: Look.text(14, color: c.dim))],
                ]),
          body: p == null
              ? _empty()
              : ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 18), children: [
                  Measure(at / pieces!.length, tall: 6),
                  const SizedBox(height: 16),
                  Tape(sound, seconds: p.seconds, flac: flac, loading: hearing),
                  const SizedBox(height: 14),
                  Leaf(
                    padding: EdgeInsets.zero,
                    child: Lined(
                      ltr: p.lang == 'en',
                      child: SizedBox(width: double.infinity, child: Directionality(textDirection: _way(p.lang), child: Marked(p.text ?? p.draft, p.draft))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(p.change == 0 ? 'کارکوونکي د سمّاع متن نه دی بدل کړی.' : 'رنګ شوې کلمې کارکوونکي سمې کړې دي.', style: Look.text(15.5, color: c.dim)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    Stamp(languages[p.lang] ?? p.lang),
                    Stamp(p.source),
                    p.db < 15 ? Stamp('شور لري', icon: Icons.grain_rounded, color: c.wait) : Stamp('پاک غږ', icon: Icons.volume_up_rounded, color: c.yes),
                    if (_said[p.id] case final yes?) Stamp(yes ? 'منلې مو ده' : 'رد کړې مو ده', color: yes ? c.yes : c.no),
                  ]),
                  Notice(trouble, again: hear),
                ]),
        ),
      ),
    );
  }

  Widget _empty() {
    if (trouble != null) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Notice(trouble, again: _load)));
    if (pieces == null) return const Center(child: CircularProgressIndicator());
    final yes = _said.values.where((v) => v).length;
    return Nothing(
      Icons.task_alt_rounded,
      'د ${widget.person.name} کار مو ټول وکوت',
      text: '${digits(yes)} ومنل شوې، ${digits(_said.length - yes)} رد شوې.',
      action: KeyButton('بېرته', kind: KeyKind.plain, onPressed: () => Navigator.of(context).pop()),
    );
  }
}

/// A list of clips of one state: one's own, or (for the owner) of [who].
class ClipsPage extends StatefulWidget {
  const ClipsPage(this.title, this.state, {super.key, this.who});

  final String title;
  final String state;
  final String? who;

  @override
  State<ClipsPage> createState() => _ClipsPageState();
}

class _ClipsPageState extends State<ClipsPage> with _OneByOne {
  int _of = 0;
  String? _on;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_more) return;
    _more = true;
    try {
      final got = await teacher.room.clips([widget.state], who: widget.who, first: pieces?.length ?? 0);
      if (!mounted) return;
      setState(() {
        (pieces ??= []).addAll(got.clips);
        _of = got.of;
        trouble = null;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    } finally {
      _more = false;
    }
  }

  Future<void> _tap(int i) async {
    if (_on == pieces![i].id && !hearing) return sound.toggle();
    _on = pieces![i].id;
    at = i;
    await hear();
  }

  void _gone(Piece p) => setState(() {
        pieces!.remove(p);
        _of--;
        if (_on == p.id) {
          _on = null;
          unawaited(sound.stop());
        }
      });

  Future<void> _edit(Piece p) async {
    unawaited(sound.stop());
    final done = await openPage<bool>(context, CorrectPage(only: p));
    if (done == true && mounted) _gone(p);
  }

  Future<void> _judge(Piece p, bool yes) async {
    if (await attempt(context, () => teacher.room.judge(ids: [p.id], yes: yes))) _gone(p);
  }

  @override
  Widget build(BuildContext context) {
    final list = pieces;
    return Sheet(
      list == null ? widget.title : '${widget.title}: ${digits(_of)}',
      body: list == null
          ? (trouble == null ? const Center(child: CircularProgressIndicator()) : Center(child: Notice(trouble, again: _load)))
          : list.isEmpty
              ? const Nothing(Icons.inbox_rounded, 'دلته څه نشته')
              : ListenableBuilder(
                  listenable: sound,
                  builder: (context, _) => ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
                    itemCount: list.length + (list.length < _of ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == list.length) {
                        WidgetsBinding.instance.addPostFrameCallback((_) => _load());
                        return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
                      }
                      return _row(context, i, list[i]);
                    },
                  ),
                ),
    );
  }

  Widget _row(BuildContext context, int i, Piece p) {
    final c = Look.of(context);
    final on = _on == p.id, owner = teacher.me?.isOwner ?? false, judges = owner && widget.who != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Leaf(
        padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconButton(
            tooltip: on && sound.playing ? 'ودروئ' : 'واورئ',
            onPressed: () => _tap(i),
            icon: on && hearing
                ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                : Icon(on && sound.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 36, color: c.dark ? Look.marigold : Look.board),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(p.text ?? p.draft, textDirection: _way(p.lang), style: Look.text(17.5, color: c.ink, height: 1.75)),
              Text('${languages[p.lang]} · ${digits(p.seconds.round())} ث · ${p.source}${p.learnt ? ' · په روزنه کې' : ''}', style: Look.text(14.5, color: c.dim)),
              if (p.note != null) Text('مدیر: ${p.note}', style: Look.text(15.5, color: c.no, weight: FontWeight.w700)),
              Wrap(spacing: 4, children: [
                if (judges && p.state != 'yes')
                  TextButton.icon(style: TextButton.styleFrom(foregroundColor: c.yes), onPressed: () => _judge(p, true), icon: const Icon(Icons.check_rounded), label: const Text('ومنئ')),
                if (judges && p.state != 'no')
                  TextButton.icon(style: TextButton.styleFrom(foregroundColor: c.no), onPressed: () => _judge(p, false), icon: const Icon(Icons.close_rounded), label: const Text('رد')),
                if (owner || p.state != 'yes') TextButton.icon(onPressed: () => _edit(p), icon: const Icon(Icons.edit_rounded), label: const Text('سم کړئ')),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
