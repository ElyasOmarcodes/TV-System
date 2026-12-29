import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/teacher.dart';
import 'files.dart';
import 'kit.dart';
import 'look.dart';
import 'motion.dart';
import 'player.dart';
import 'scope.dart';
import 'words.dart';

TextDirection way(String lang) => lang == 'en' ? TextDirection.ltr : TextDirection.rtl;

(IconData, Tone) sourceMark(String kind) => switch (kind) {
      'mic' => (Icons.mic_rounded, Tone.rose),
      'read' => (Icons.menu_book_rounded, Tone.amber),
      'radio' => (Icons.radio_rounded, Tone.sky),
      _ => (Icons.audio_file_rounded, Tone.sea),
    };

(String, IconData, Tone) stateMark(String state) => switch (state) {
      'yes' => ('منل شوې', Icons.check_circle_rounded, Tone.leaf),
      'no' => ('رد شوې', Icons.cancel_rounded, Tone.rose),
      'waiting' => ('په تمه', Icons.schedule_rounded, Tone.amber),
      _ => ('د سمولو', Icons.edit_note_rounded, Tone.violet),
    };

/// What is known of a clip, in short words.
class Marks extends StatelessWidget {
  const Marks(this.p, {super.key, this.state = false});
  final Piece p;
  final bool state;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = sourceMark(p.kind);
    final (name, mark, colour) = stateMark(p.state);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (state) Tag(name, icon: mark, tone: colour),
      Tag(languages[p.lang] ?? p.lang, icon: Icons.translate_rounded),
      Tag(p.source, icon: icon, tone: tone),
      if (p.db >= 30) const Tag('پاک غږ', icon: Icons.graphic_eq_rounded, tone: Tone.leaf) else if (p.db < 15) const Tag('شور لري', icon: Icons.grain_rounded, tone: Tone.rose),
      if (p.learnt) const Tag('په روزنه کې', icon: Icons.school_rounded, tone: Tone.violet),
    ]);
  }
}

/// A text with the words marked that somebody changed.
class Marked extends StatelessWidget {
  const Marked(this.text, this.draft, {super.key, this.lang = 'ps', this.style});
  final String text;
  final String draft;
  final String lang;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), space = RegExp(r'\s+');
    final words = text.split(space), mark = changed(draft.split(space), words);
    final on = TextStyle(background: Paint()..color = l.marker);
    return Text.rich(
      TextSpan(children: [
        for (final (i, w) in words.indexed) ...[TextSpan(text: w, style: mark[i] ? on : null), const TextSpan(text: ' ')],
      ]),
      textDirection: way(lang),
      style: style ?? l.script,
    );
  }
}

/// Sounds of clips, fetched before they are needed.
class _Sounds {
  _Sounds(this.room);
  final ClassRoom room;
  final _have = <String, Future<Uint8List>>{};

  Future<Uint8List> of(Piece p) => _have.putIfAbsent(p.id, () => room.hear(p.id, p.seconds)..ignore());

  void soon(Iterable<Piece> next) => next.forEach(of);
  bool has(Piece p) => _have.containsKey(p.id);
  void forget(Piece p) => _have.remove(p.id);
}

/// What the pages of clips share: one after another, and its sound.
mixin OneByOne<T extends StatefulWidget> on State<T> {
  late final Teacher teacher = Scope.of(context).teacher;
  late final sound = ClipSound(enabled: Scope.of(context).sound, speed: teacher.keep.speed.value, loop: teacher.keep.loop.value);
  late final _sounds = _Sounds(teacher.room);

  List<Piece>? pieces;
  int at = 0;
  String? trouble;
  bool hearing = false;

  /// The sound of the clip that is shown.
  Uint8List? flac;

  @override
  void initState() {
    super.initState();
    sound; // made now: it is needed to the end, whatever comes
  }

  Piece? get piece => pieces == null || at >= pieces!.length ? null : pieces![at];

  @override
  void dispose() {
    sound.dispose();
    super.dispose();
  }

  Future<void> hear({bool? play}) async {
    final p = piece;
    if (p == null) return sound.stop();
    setState(() {
      hearing = true;
      trouble = null;
      flac = null;
    });
    unawaited(sound.stop());
    try {
      final got = await _sounds.of(p);
      if (!mounted || piece?.id != p.id) return;
      setState(() {
        hearing = false;
        flac = got;
      });
      await sound.open(got, play: play ?? teacher.keep.autoplay.value);
      _sounds.soon(pieces!.skip(at + 1).take(3));
    } on ClassError catch (e) {
      _sounds.forget(p);
      if (mounted && piece?.id == p.id) {
        setState(() {
          hearing = false;
          trouble = e.message;
        });
      }
    }
  }

  Widget get listen => Listen(sound, seconds: piece!.seconds, flac: flac, loading: hearing);
}

// ---------------------------------------------------------------- one clip
/// Everything about one clip, and what can be done with it. Returns true when
/// it is not any more what it was.
Future<bool> showPiece(BuildContext context, Piece p) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _PieceSheet(p),
    ) ??
    false;

class _PieceSheet extends StatefulWidget {
  const _PieceSheet(this.p);
  final Piece p;

  @override
  State<_PieceSheet> createState() => _PieceSheetState();
}

class _PieceSheetState extends State<_PieceSheet> with OneByOne {
  @override
  void initState() {
    super.initState();
    pieces = [widget.p];
    WidgetsBinding.instance.addPostFrameCallback((_) => hear());
  }

  Future<void> _judge(bool yes) async {
    var why = '';
    if (!yes) {
      final said = await askWhy(context, widget.p.name);
      if (said == null) return;
      why = said;
    }
    if (mounted && await attempt(context, () => teacher.room.judge(ids: [widget.p.id], yes: yes, note: why)) && mounted) Navigator.pop(context, true);
  }

  Future<void> _edit() async {
    unawaited(sound.stop());
    final done = await openPage<bool>(context, CorrectPage(only: widget.p));
    if (done == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _drop() async {
    if (!await sure(context, 'دا ټوټه پاکه کړئ؟', 'غږ او متن یې د تل لپاره پاکېږي.', 'پاکه یې کړئ') || !mounted) return;
    if (await attempt(context, () => teacher.room.leaveOut(widget.p.id)) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = widget.p, owner = teacher.me?.isOwner ?? false, mine = owner || p.state != 'yes';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Container(width: 44, height: 5, decoration: ShapeDecoration(color: l.line, shape: const StadiumBorder()))),
        const SizedBox(height: 16),
        if (owner)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              Face(p.name, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text(p.name, style: l.title)),
              if (p.sent != null) Text(whenWas(p.sent), style: l.small),
            ]),
          ),
        listen,
        const SizedBox(height: 10),
        Notice(trouble, again: hear),
        SelectionArea(child: Marked(p.text ?? p.draft, p.draft, lang: p.lang)),
        if (p.text != null && p.text != p.draft) ...[
          const SizedBox(height: 4),
          Text('سمّاع لیکلي وو: ${p.draft}', textDirection: way(p.lang), style: l.small.copyWith(fontSize: 14.5)),
        ],
        const SizedBox(height: 12),
        Marks(p, state: true),
        if (p.note != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice('مدیر ویلي: ${p.note}', tone: Tone.amber)),
        const SizedBox(height: 18),
        if (owner && p.state != 'open') ...[
          Row(children: [
            if (p.state != 'no') Expanded(child: Cta('رد', icon: Icons.close_rounded, kind: Kind.soft, tone: Tone.rose, onTap: () => _judge(false))),
            if (p.state == 'waiting') const SizedBox(width: 10),
            if (p.state != 'yes') Expanded(flex: 2, child: Cta('ومنئ', icon: Icons.check_rounded, kind: Kind.yes, onTap: () => _judge(true))),
          ]),
          const SizedBox(height: 10),
        ],
        Row(children: [
          if (mine) ...[
            Expanded(child: Cta('سم کړئ', icon: Icons.edit_rounded, kind: Kind.plain, tall: 50, onTap: _edit)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Cta('کاپي', icon: Icons.copy_rounded, kind: Kind.plain, tall: 50, onTap: () async {
              await Clipboard.setData(ClipboardData(text: p.text ?? p.draft));
              if (context.mounted) Navigator.pop(context, false);
            }),
          ),
          if (mine) ...[const SizedBox(width: 10), Dot(Icons.delete_outline_rounded, tip: 'پاکه یې کړئ', size: 50, ground: l.sunk, color: l.no, onTap: _drop)],
        ]),
      ]),
    );
  }
}

/// Why a text is sent back. Null: not at all.
Future<String?> askWhy(BuildContext context, String name) async {
  final got = await choose<String>(
    context,
    title: 'ولې یې ردوئ؟',
    text: '$name به ستاسو ځواب وویني او بیا یې سمولای شي.',
    of: (context) => [
      for (final (icon, r) in const [
        (Icons.spellcheck_rounded, 'متن سم نه دی'),
        (Icons.short_text_rounded, 'ځینې کلمې پاتې دي'),
        (Icons.hearing_disabled_rounded, 'غږ ښه نه اورېدل کېږي'),
        (Icons.translate_rounded, 'ژبه غلطه ټاکل شوې'),
      ])
        Leaf(flat: true, ground: Look.of(context).sunk, round: 22, pad: EdgeInsets.zero, child: Row2(icon: icon, title: r, tone: Tone.rose, onTap: () => Navigator.pop(context, r))),
      Row(children: [
        Expanded(child: Cta('بل دلیل', icon: Icons.edit_rounded, kind: Kind.plain, tall: 50, onTap: () => Navigator.pop(context, '…'))),
        const SizedBox(width: 10),
        Expanded(child: Cta('بې دلیله', kind: Kind.plain, tall: 50, onTap: () => Navigator.pop(context, ''))),
      ]),
    ],
  );
  if (got != '…' || !context.mounted) return got == '…' ? null : got;
  return write(context, icon: Icons.edit_rounded, tone: Tone.rose, title: 'خپل دلیل ولیکئ', yes: 'ردول', lines: 2);
}

// ---------------------------------------------------------------- writing down
/// The text as it is written: words the model was not sure of, and words that
/// are usually written differently, are underlined.
class Paper extends TextEditingController {
  Set<String> doubt = const {};
  Set<String> odd = const {};
  Color doubtColor = Colors.amber;
  Color oddColor = Colors.red;

  void mark({Set<String>? doubt, Set<String>? odd}) {
    this.doubt = doubt ?? this.doubt;
    this.odd = odd ?? this.odd;
    notifyListeners();
  }

  static final _word = RegExp(r'[^\s،؛؟!.,:«»()"]+');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (doubt.isEmpty && odd.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final spans = <TextSpan>[];
    var from = 0;
    for (final m in _word.allMatches(text)) {
      final w = m[0]!, bad = odd.contains(w), unsure = doubt.contains(w);
      if (!bad && !unsure) continue;
      if (m.start > from) spans.add(TextSpan(text: text.substring(from, m.start)));
      spans.add(TextSpan(
        text: w,
        style: TextStyle(decoration: TextDecoration.underline, decorationColor: bad ? oddColor : doubtColor, decorationStyle: bad ? TextDecorationStyle.wavy : TextDecorationStyle.dotted, decorationThickness: bad ? 1.6 : 2.4),
      ));
      from = m.end;
    }
    if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: spans);
  }

  /// Puts [s] where the cursor is.
  void put(String s) {
    final at = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    value = TextEditingValue(text: text.replaceRange(at.start, at.end, s), selection: TextSelection.collapsed(offset: at.start + s.length));
  }

  void swap(String word, String better) {
    final now = text.replaceAllMapped(_word, (m) => m[0] == word ? better : m[0]!);
    value = TextEditingValue(text: now, selection: TextSelection.collapsed(offset: now.length));
  }
}

/// Letters many keyboards do not have.
const _letters = {
  'ps': ['ښ', 'ږ', 'ځ', 'څ', 'ټ', 'ډ', 'ړ', 'ڼ', 'ګ', 'ې', 'ۍ', 'ئ', 'ي', 'ی', '،', '؟', '۔'],
  'fa': ['پ', 'چ', 'ژ', 'گ', 'ک', 'ی', 'ئ', 'آ', '،', '؟', '؛'],
  'ar': ['ة', 'ى', 'أ', 'إ', 'آ', 'ؤ', 'ئ', 'ء', '،', '؟', '؛'],
  'en': ["'", ',', '.', '?'],
};

/// Writes down what is heard, clip after clip. With [only] it is one clip, to
/// be mended.
class CorrectPage extends StatefulWidget {
  const CorrectPage({super.key, this.only, this.from});

  final Piece? only;

  /// The piece that is shown first; the others are before and after it.
  final String? from;

  @override
  State<CorrectPage> createState() => _CorrectPageState();
}

class _CorrectPageState extends State<CorrectPage> with OneByOne {
  final _text = Paper();
  final _focus = FocusNode();
  String _lang = 'ps';
  int _done = 0;
  bool _busy = false;

  /// Left out, but for a moment it can be brought back.
  Piece? _left;
  int _leftAt = 0;
  Timer? _leaving;

  /// The ends are being drawn in.
  final _cut = ValueNotifier<(double, double)>((0, 1));
  bool _cutting = false;

  List<({String word, String? better})> _odd = const [];
  Timer? _spelling;
  String _spelt = '';

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _cut.addListener(() => sound.only = _cut.value);
    if (widget.only case final p?) {
      pieces = [p];
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _leaveNow();
    _spelling?.cancel();
    _text.dispose();
    _focus.dispose();
    _cut.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      pieces = null;
      trouble = null;
    });
    try {
      final got = await teacher.toCorrect();
      if (!mounted) return;
      setState(() {
        _order([for (final p in got) if (p.id != _left?.id) p]);
        at = math.max(0, pieces!.indexWhere((p) => p.id == widget.from));
      });
      _show();
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  /// Which file a piece belongs to.
  var _file = <String, Batch>{};

  void _order(List<Piece> all) {
    final files = batches(all);
    pieces = [for (final b in files) ...b.open];
    _file = {for (final b in files) for (final p in b.open) p.id: b};
  }

  /// To another piece; this one stays as it is, and so does what was written.
  void _to(int i) {
    if (pieces == null || i < 0 || i >= pieces!.length || i == at || _busy) return;
    _note();
    at = i;
    _show();
  }

  void _note() {
    final p = piece;
    if (p == null || widget.only != null) return;
    _text.text == (p.text ?? p.draft) ? teacher.drafts.remove(p.id) : teacher.drafts[p.id] = _text.text;
  }

  Future<void> _list() async {
    _note();
    unawaited(sound.stop());
    final to = await openPage<Piece>(context, PiecesPage(at: piece));
    if (!mounted || to == null) return;
    final i = pieces!.indexWhere((p) => p.id == to.id);
    if (i == at) return;
    if (i >= 0) {
      at = i;
      return _show();
    }
    // It came in while this page was open.
    setState(() => _order([to, ...pieces!]));
    at = pieces!.indexWhere((p) => p.id == to.id);
    _show();
  }

  void _show() {
    final p = piece;
    if (p != null) _lang = p.lang;
    _odd = const [];
    _spelt = '';
    _cutting = false;
    final words = (p?.draft ?? '').split(' ');
    _text
      ..doubt = {if (p != null) for (final i in p.doubt) if (i < words.length) words[i]}
      ..odd = const {}
      ..text = p == null ? '' : teacher.drafts[p.id] ?? p.text ?? p.draft;
    trouble = null;
    unawaited(hear());
    if (mounted) setState(() {});
  }

  void _changed() {
    if (!teacher.can('spell') || _lang == 'en' || _text.text == _spelt) return;
    _spelling?.cancel();
    _spelling = Timer(const Duration(milliseconds: 700), _spell);
  }

  Future<void> _spell() async {
    final text = _spelt = _text.text;
    if (text.trim().isEmpty) return;
    try {
      final odd = await teacher.room.spell(text, _lang);
      if (!mounted || _text.text != text) return;
      setState(() => _odd = odd);
      _text.mark(odd: {for (final o in odd) o.word});
    } on ClassError catch (_) {} // the text can be sent without it
  }

  void _next() {
    if (widget.only != null) return Navigator.of(context).pop(true);
    final p = pieces!.removeAt(at);
    _sounds.forget(p);
    teacher.drafts.remove(p.id);
    if (at >= pieces!.length) at = 0; // those that were passed over
    _show();
    if (pieces!.isEmpty && _done > 0) party(context);
  }

  Future<void> _send() async {
    final p = piece;
    if (p == null || _busy) return;
    if (widget.only == null) return _sendOn(p);
    setState(() {
      _busy = true;
      trouble = null;
    });
    try {
      await teacher.room.write(p.id, _text.text, _lang);
      if (!mounted) return;
      HapticFeedback.lightImpact();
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

  static final _numbers = RegExp('[0-9۰-۹٠-٩]');

  /// The next piece is there at once; this one goes to the server meanwhile,
  /// and comes back only if something is wrong with it.
  void _sendOn(Piece p) {
    final text = _text.text, lang = _lang, place = at;
    if (text.trim().isEmpty || _numbers.hasMatch(text)) {
      setState(() => trouble = text.trim().isEmpty ? 'لومړی متن ولیکئ.' : 'عددونه په کلمو ولیکئ.');
      return;
    }
    HapticFeedback.lightImpact();
    _done++;
    final room = teacher.room, of = teacher; // also when this page is left
    of.writing[p.id] = () async {
      try {
        await room.write(p.id, text, lang);
        of.drafts.remove(p.id);
      } on ClassError catch (e) {
        of.drafts[p.id] = text;
        if (!mounted) return;
        _note();
        _done--;
        pieces!.insert(at = math.min(place, pieces!.length), p);
        _show();
        setState(() {
          _lang = lang;
          trouble = e.message;
        });
      } finally {
        unawaited(of.writing.remove(p.id));
        if (!mounted) unawaited(of.refresh()); // the numbers on the first page
      }
    }();
    _next();
  }

  void _leave() {
    final p = piece;
    if (p == null || _busy) return;
    _leaveNow();
    _left = p;
    _leftAt = at;
    _leaving = Timer(const Duration(seconds: 5), _leaveNow);
    if (widget.only != null) {
      _leaveNow();
      return Navigator.of(context).pop(true);
    }
    toast(context, 'دا ټوټه پاکه شوه.', action: 'بېرته یې راوله', onAction: _bringBack);
    _next();
  }

  void _bringBack() {
    final p = _left;
    if (p == null || !mounted) return;
    _leaving?.cancel();
    _left = null;
    _note();
    (pieces ??= []).insert(at = math.min(_leftAt, pieces!.length), p);
    _show();
  }

  void _leaveNow() {
    _leaving?.cancel();
    final p = _left;
    _left = null;
    if (p != null) unawaited(teacher.room.leaveOut(p.id).then((_) {}, onError: (_) {})); // it comes again next time
  }

  Future<void> _shorten() async {
    final p = piece!;
    final (a, b) = _cut.value;
    setState(() => _busy = true);
    Piece? now;
    final ok = await attempt(context, () async => now = await teacher.room.cut(p.id, a * p.seconds, b * p.seconds));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok || now == null) return;
    _sounds.forget(p);
    final text = _text.text;
    pieces![at] = now!;
    if (_file[p.id] case final b?) b.open[b.open.indexWhere((o) => o.id == p.id)] = now!;
    _cutting = false;
    unawaited(hear());
    _text.text = text;
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = piece;
    _text
      ..doubtColor = l.dark ? Tone.amber.light : Tone.amber.deep
      ..oddColor = l.no;
    final keys = MediaQuery.sizeOf(context).width >= 760;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
        const SingleActivator(LogicalKeyboardKey.space, control: true): sound.toggle,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true, shift: true): () => sound.skip(-2),
        const SingleActivator(LogicalKeyboardKey.arrowRight, control: true, shift: true): () => sound.skip(2),
      },
      child: Focus(
        autofocus: true,
        child: Stage(
          widget.only != null || p == null ? 'متن سمول' : '${digits(pieces!.length)} ټوټې پاتې',
          under: _done > 0 ? 'نن مو ${digits(_done)} ولېږلې' : null,
          tone: Tone.violet,
          actions: [
            if (p != null && widget.only == null) Dot(Icons.format_list_numbered_rounded, key: const Key('list'), tip: 'ټولې ټوټې', onTap: _list),
            if (p != null && teacher.can('cut') && !_cutting)
              Dot(Icons.content_cut_rounded, tip: 'غږ لنډ کړئ', onTap: () {
                _cut.value = (0, 1);
                setState(() => _cutting = true);
              }),
          ],
          foot: p == null
              ? null
              : _cutting
                  ? Row(children: [
                      Expanded(child: Cta('پرېږدئ', kind: Kind.plain, onTap: () {
                        sound.only = null;
                        setState(() => _cutting = false);
                      })),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: Cta('همدومره وساتئ', key: const Key('cut-ok'), icon: Icons.content_cut_rounded, busy: _busy, onTap: _shorten)),
                    ])
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        Expanded(flex: 2, child: Cta('پاکه یې کړئ', key: const Key('clip-skip'), icon: Icons.delete_outline_rounded, kind: Kind.plain, onTap: _busy ? null : _leave)),
                        const SizedBox(width: 10),
                        Expanded(flex: 4, child: Cta('سم دی، ولېږئ', key: const Key('clip-send'), icon: Icons.check_rounded, busy: _busy, onTap: _send)),
                      ]),
                      if (keys) ...[const SizedBox(height: 8), Text('Ctrl + Space غږ  ·  Ctrl + Enter لېږل', textDirection: TextDirection.ltr, style: l.small)],
                    ]),
          body: p == null ? _empty() : _paper(context, p),
        ),
      ),
    );
  }

  Widget _paper(BuildContext context, Piece p) {
    final l = Look.of(context);
    final better = [for (final o in _odd) if (o.better != null) o], unknown = [for (final o in _odd) if (o.better == null) o.word];
    return Pages([
      if (widget.only == null && !_cutting) _place(l, p),
      Swap(
        key: const Key('sound'),
        Leaf(
          key: ValueKey(p.id),
          pad: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: _cutting
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('دواړه څنډې راکاږئ. یوازې منځنۍ برخه پاتې کېږي.', style: l.small.copyWith(fontSize: 14.5)),
                  const SizedBox(height: 8),
                  Listen(sound, seconds: p.seconds, flac: flac, loading: hearing, cut: _cut),
                ])
              : listen,
        ),
      ),
      if (p.note != null) Padding(padding: const EdgeInsets.only(top: 14), child: Notice('مدیر ویلي: ${p.note}', tone: Tone.amber, icon: Icons.chat_bubble_outline_rounded)),
      const SizedBox(height: 14),
      Leaf(
        pad: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Pick<String>(value: _lang, of: tongues(), tone: Tone.violet, onPick: (v) {
            setState(() => _lang = v);
            _spelt = '';
            _changed();
          }),
          const SizedBox(height: 10),
          TextField(
            key: const Key('clip-text'),
            controller: _text,
            focusNode: _focus,
            minLines: 3,
            maxLines: null,
            textDirection: way(_lang),
            style: l.script,
            autocorrect: false,
            scrollPadding: const EdgeInsets.fromLTRB(20, 100, 20, 70),
            decoration: InputDecoration(
              hintText: 'هر څه چې اورئ، هماغه ولیکئ…',
              hintStyle: l.script.copyWith(color: l.faint),
              filled: false,
              isCollapsed: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final s in _letters[_lang]!)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Press(
                    label: s,
                    deep: 0.1,
                    onTap: () => _text.put(s),
                    child: Container(
                      width: 42,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(color: l.sunk, shape: Look.round(15)),
                      child: ExcludeSemantics(child: Text(s, textScaler: TextScaler.noScaling, style: l.title.copyWith(fontSize: 18, height: 1.4))),
                    ),
                  ),
                ),
            ]),
          ),
          Row(children: [
            Expanded(child: Text('عددونه په کلمو: «شل»، نه «۲۰»', style: l.small)),
            if (_text.text != p.draft)
              TextButton.icon(
                onPressed: () => setState(() => _text.text = p.draft),
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('د سمّاع متن'),
              ),
          ]),
        ]),
      ),
      if (better.isNotEmpty) ...[
        const Part('ښه املا', top: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in better)
            Press(
              onTap: () => _text.swap(o.word, o.better!),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: ShapeDecoration(color: Tone.leaf.veil(l), shape: const StadiumBorder()),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: o.word, style: l.body.copyWith(color: l.dim, decoration: TextDecoration.lineThrough)),
                  const TextSpan(text: '  ←  '),
                  TextSpan(text: o.better, style: l.title.copyWith(color: Tone.leaf.word(l))),
                ])),
              ),
            ),
        ]),
      ],
      if (unknown.isNotEmpty) ...[
        const Part('دا کلمې یو ځل بیا وګورئ', top: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final w in unknown.take(8)) Tag(w, tone: Tone.rose)]),
      ],
      if (p.doubt.isNotEmpty && _text.doubt.any(_text.text.contains))
        Padding(padding: const EdgeInsets.only(top: 14), child: Notice('ټکي لرونکې کلمې سمّاع ته روښانه نه وې. هغه ښه واورئ.', tone: Tone.amber, icon: Icons.lightbulb_outline_rounded)),
      Padding(padding: const EdgeInsets.only(top: 14), child: Notice(trouble, again: _sounds.has(p) ? null : hear)),
    ]);
  }

  /// Where one is: the file, the number in it, and the ways to its neighbours.
  Widget _place(Look l, Piece p) {
    final b = _file[p.id], n = b?.numberOf(p), of = b == null ? 0 : (p.places > 0 ? p.places : b.open.length);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Dot(Icons.chevron_left_rounded, key: const Key('before'), tip: 'مخکینۍ ټوټه', size: 44, onTap: at > 0 ? () => _to(at - 1) : null),
        Expanded(
          child: InkWell(
            key: const Key('where'),
            borderRadius: BorderRadius.circular(16),
            onTap: _list,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Column(children: [
                Text(n == null ? 'ټوټه' : 'ټوټه ${digits(n)} له ${digits(of)}', style: l.title),
                Text(b?.title ?? p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.small),
              ]),
            ),
          ),
        ),
        Dot(Icons.chevron_right_rounded, key: const Key('after'), tip: 'بله ټوټه', size: 44, onTap: at + 1 < pieces!.length ? () => _to(at + 1) : null),
      ]),
    );
  }

  Widget _empty() {
    if (trouble != null) return Alone(Notice(trouble, again: _load));
    if (pieces == null) return const Alone(Waiting(rows: 3));
    return Alone(
      Nothing(
        _done > 0 ? Icons.celebration_rounded : Icons.task_alt_rounded,
        _done > 0 ? Tone.amber : Tone.violet,
        _done > 0 ? 'مننه! ټولې ټوټې مو سمې کړې' : 'اوس د سمولو څه نشته',
        text: _done > 0 ? '${digits(_done)} ټوټې مدیر ته ولاړې. هغه یې ګوري او مني یې.' : 'غږ ثبت کړئ، فایل راوړئ، یا د راډیو غږونه وغواړئ.',
        action: Cta('بېرته', kind: Kind.plain, onTap: () => Navigator.of(context).pop(true)),
      ),
    );
  }
}
