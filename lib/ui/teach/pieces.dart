import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../teach/class_room.dart';
import '../../teach/clip_sound.dart';
import '../../teach/teacher.dart';
import '../glass.dart';
import '../theme.dart';
import '../widgets.dart';
import 'parts.dart';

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

/// What the page of corrections and the page of judgement share: one clip
/// after another, its sound, and the player of the app silent meanwhile.
mixin _OneByOne<T extends StatefulWidget> on State<T> {
  late final AppServices app = AppScope.of(context);
  late final Teacher teacher = app.teacher;
  late final sound = ClipSound(enabled: app.player.enabled);
  late final _sounds = _Sounds(teacher.room);

  List<Piece>? pieces;
  int at = 0;
  String? trouble;
  bool hearing = false;

  Piece? get piece => pieces == null || at >= pieces!.length ? null : pieces![at];

  @override
  void initState() {
    super.initState();
    app.quiet();
  }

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
    });
    unawaited(sound.stop());
    try {
      final flac = await _sounds.of(p.id);
      if (!mounted || piece?.id != p.id) return;
      setState(() => hearing = false);
      await sound.open(flac, play: play);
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
  final _focus = FocusNode();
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
    _focus.dispose();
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
    final t = Theme.of(context).textTheme;
    final p = piece;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
        const SingleActivator(LogicalKeyboardKey.space, control: true): sound.toggle,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.only != null || p == null ? 'متن سمول' : '$_of ټوټې پاتې'),
            actions: [
              if (_done > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: Center(child: Tag('$_done واستول شوې', icon: Icons.check_circle_rounded, color: AppColors.ok)),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: p == null ? _empty() : Column(children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 14), children: [
                      Panel(
                        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _Step('1', 'واورئ'),
                          const SizedBox(height: 8),
                          SoundBar(sound, seconds: p.seconds, loading: hearing),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      Panel(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _Step('2', 'متن سم کړئ: هر څه چې اورئ، هماغه ولیکئ'),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('clip-text'),
                            controller: _text,
                            focusNode: _focus,
                            minLines: 3,
                            maxLines: 8,
                            textDirection: _lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
                            style: t.bodyLarge?.copyWith(fontSize: 19, height: 1.9),
                            autocorrect: false,
                            decoration: const InputDecoration(hintText: 'دلته ولیکئ…'),
                          ),
                          const SizedBox(height: 10),
                          LangChoice(_lang, onChanged: (v) => setState(() => _lang = v)),
                          const SizedBox(height: 10),
                          Text('عددونه په کلمو ولیکئ: «شل»، نه «۲۰».', style: t.bodySmall),
                          if (p.note != null) Trouble('مدیر ویلي: ${p.note}'),
                        ]),
                      ),
                      Trouble(trouble, again: _sounds.has(p.id) ? null : hear),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                    child: Column(children: [
                      Row(children: [
                        OutlinedButton.icon(
                          key: const Key('clip-skip'),
                          onPressed: _busy ? null : _leave,
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('پرېږدئ'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('clip-send'),
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                            onPressed: _busy ? null : _send,
                            icon: _busy
                                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
                                : const Icon(Icons.check_rounded),
                            label: const Text('سم دی، ولېږئ'),
                          ),
                        ),
                      ]),
                      if (wide) ...[
                        const SizedBox(height: 6),
                        Text('Ctrl+Space: غږ  ·  Ctrl+Enter: ولېږئ', style: t.labelSmall),
                      ],
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty() {
    if (trouble != null) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Trouble(trouble, again: _load)));
    if (pieces == null) return const Center(child: CircularProgressIndicator());
    return EmptyState(
      icon: Icons.verified_rounded,
      title: _done > 0 ? 'مننه! ټولې ټوټې مو سمې کړې' : 'اوس د سمولو څه نشته',
      text: _done > 0 ? '$_done ټوټې مدیر ته ولاړې. هغه یې ګوري او مني یې.' : 'غږ ثبت کړئ، فایل راوړئ، یا د راډیو غږونه وغواړئ.',
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('بېرته'))],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.text);
  final String n;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.14), shape: BoxShape.circle),
        child: Text(n, style: TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.2, color: scheme.primary)),
      ),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
    ]);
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
    final why = await showGlassSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('ولې یې ردوئ؟', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            for (final r in _reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => Navigator.pop(context, r),
                  child: Text(r),
                ),
              ),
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
    final done = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => CorrectPage(only: p)));
    if (done == true && mounted) {
      _said[p.id] = true;
      _go(at + 1);
    }
  }

  Future<void> _rest(bool yes) async {
    final rest = [for (final p in pieces!.skip(at)) p.id];
    final ok = yes
        ? await sure(context, 'ټولې پاتې ${rest.length} ټوټې ومنئ؟', 'دا به بې اورېدلو ومنل شي.', 'ټولې یې ومنئ', danger: false)
        : await sure(context, 'ټولې پاتې ${rest.length} ټوټې رد کړئ؟', 'کارکوونکی یې بیا سمولای شي.', 'ټولې رد کړئ');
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
    final t = Theme.of(context).textTheme;
    final p = piece;
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? widget.person.name : '${widget.person.name}: ${at + 1} له ${pieces!.length}'),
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
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: p == null ? _empty() : Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 14), children: [
                  Panel(padding: const EdgeInsets.all(12), child: SoundBar(sound, seconds: p.seconds, loading: hearing)),
                  const SizedBox(height: 12),
                  Panel(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Directionality(
                        textDirection: p.lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
                        child: Changed(p.text ?? p.draft, p.draft, style: t.bodyLarge?.copyWith(fontSize: 20, height: 2)),
                      ),
                      const SizedBox(height: 14),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        Tag(teachLangs[p.lang] ?? p.lang, icon: Icons.translate_rounded),
                        Tag(p.source, icon: Icons.graphic_eq_rounded, tooltip: p.title),
                        p.db < 15
                            ? const Tag('شور لري', icon: Icons.grain_rounded, color: AppColors.warn)
                            : const Tag('پاک غږ', icon: Icons.volume_up_rounded, color: AppColors.ok),
                        if (_said[p.id] case final yes?) Tag(yes ? 'منلې مو ده' : 'رد کړې مو ده', color: yes ? AppColors.ok : AppColors.live),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    p.change == 0 ? 'کارکوونکي د موډل متن نه دی بدل کړی.' : 'ژېړې کلمې کارکوونکي سمې کړې دي.',
                    textAlign: TextAlign.center,
                    style: t.bodySmall,
                  ),
                  Trouble(trouble, again: hear),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: Row(children: [
                  Expanded(
                    flex: 4,
                    child: OutlinedButton.icon(
                      key: const Key('judge-no'),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.live, minimumSize: const Size.fromHeight(56), padding: const EdgeInsets.symmetric(horizontal: 6)),
                      onPressed: _no,
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('رد'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 5,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), padding: const EdgeInsets.symmetric(horizontal: 6)),
                      onPressed: _mend,
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text('سمول', maxLines: 1, softWrap: false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 7,
                    child: FilledButton.icon(
                      key: const Key('judge-yes'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.ok, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(56)),
                      onPressed: () => _say(true),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('ومنئ'),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _empty() {
    if (trouble != null) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Trouble(trouble, again: _load)));
    if (pieces == null) return const Center(child: CircularProgressIndicator());
    final yes = _said.values.where((v) => v).length;
    return EmptyState(
      icon: Icons.done_all_rounded,
      title: 'د ${widget.person.name} کار مو ټول وکوت',
      text: '$yes ومنل شوې، ${_said.length - yes} رد شوې.',
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('بېرته'))],
    );
  }
}

/// A list of clips of one state: one's own, or (for the owner) of [who].
class PiecesPage extends StatefulWidget {
  const PiecesPage(this.title, this.state, {super.key, this.who});

  final String title;
  final String state;
  final String? who;

  @override
  State<PiecesPage> createState() => _PiecesPageState();
}

class _PiecesPageState extends State<PiecesPage> with _OneByOne {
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
    final done = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => CorrectPage(only: p)));
    if (done == true && mounted) _gone(p);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final owner = teacher.me?.isOwner ?? false;
    final list = pieces;
    return Scaffold(
      appBar: AppBar(title: Text(list == null ? widget.title : '${widget.title}: $_of')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: list == null
                ? (trouble == null ? const Center(child: CircularProgressIndicator()) : Center(child: Trouble(trouble, again: _load)))
                : list.isEmpty
                    ? const EmptyState(icon: Icons.inbox_rounded, title: 'دلته څه نشته')
                    : ListenableBuilder(
                        listenable: sound,
                        builder: (context, _) => ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                          itemCount: list.length + (list.length < _of ? 1 : 0),
                          itemBuilder: (context, i) {
                            if (i == list.length) {
                              WidgetsBinding.instance.addPostFrameCallback((_) => _load());
                              return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
                            }
                            final p = list[i];
                            final on = _on == p.id;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Panel(
                                padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  IconButton(
                                    tooltip: 'واورئ',
                                    onPressed: () => _tap(i),
                                    icon: on && hearing
                                        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                                        : Icon(on && sound.playing ? Icons.pause_circle_rounded : Icons.play_circle_rounded, size: 34, color: scheme.primary),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                      Text(p.text ?? p.draft,
                                          textDirection: p.lang == 'en' ? TextDirection.ltr : TextDirection.rtl, style: t.bodyMedium?.copyWith(height: 1.8)),
                                      Text('${teachLangs[p.lang]} · ${p.seconds.round()} ث · ${p.source}${p.learnt ? ' · په روزنه کې' : ''}', style: t.labelSmall),
                                      if (p.note != null) Text('مدیر: ${p.note}', style: t.bodySmall?.copyWith(color: AppColors.live, fontWeight: FontWeight.w700)),
                                    ]),
                                  ),
                                  if (owner && widget.who != null && p.state != 'yes')
                                    IconButton(
                                      tooltip: 'ومنئ',
                                      onPressed: () async {
                                        if (await attempt(context, () => teacher.room.judge(ids: [p.id], yes: true))) _gone(p);
                                      },
                                      icon: const Icon(Icons.check_rounded, color: AppColors.ok),
                                    ),
                                  if (owner && widget.who != null && p.state != 'no')
                                    IconButton(
                                      tooltip: 'رد یې کړئ',
                                      onPressed: () async {
                                        if (await attempt(context, () => teacher.room.judge(ids: [p.id], yes: false))) _gone(p);
                                      },
                                      icon: const Icon(Icons.close_rounded, color: AppColors.live),
                                    ),
                                  if (owner || p.state != 'yes')
                                    IconButton(tooltip: 'متن سم کړئ', onPressed: () => _edit(p), icon: const Icon(Icons.edit_rounded)),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ),
      ),
    );
  }
}
