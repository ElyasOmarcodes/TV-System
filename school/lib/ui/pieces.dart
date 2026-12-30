import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/mixed.dart';
import '../core/said.dart';
import '../core/teacher.dart';
import 'files.dart';
import 'kit.dart';
import 'lit.dart';
import 'look.dart';
import 'motion.dart';
import 'player.dart';
import 'scope.dart';
import 'words.dart';

TextDirection way(String lang) => lang == 'en' ? TextDirection.ltr : TextDirection.rtl;

/// The colour of a language where several are in one text.
Tone tongueTone(String lang) => switch (lang) { 'ar' => Tone.leaf, 'fa' => Tone.coral, 'en' => Tone.sky, _ => Tone.violet };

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
      Tag(languagesIn(p.raw ?? '', p.lang).map((l) => languages[l] ?? l).join(' + '), icon: Icons.translate_rounded),
      Tag(p.source, icon: icon, tone: tone),
      if (p.db >= 30) const Tag('پاک غږ', icon: Icons.graphic_eq_rounded, tone: Tone.leaf) else if (p.db < 15) const Tag('شور لري', icon: Icons.grain_rounded, tone: Tone.rose),
      if (state && p.by != null) Tag('${p.by} کتلې', icon: Icons.fact_check_rounded, tone: Tone.coral),
      if (p.learnt) const Tag('په روزنه کې', icon: Icons.school_rounded, tone: Tone.violet),
    ]);
  }
}

/// A text with the words marked that somebody changed. While it is heard the
/// word that is said is lit; a word that is touched is heard.
class Marked extends StatelessWidget {
  const Marked(this.text, this.draft, {super.key, this.lang = 'ps', this.style, required this.sound, required this.said, required this.seconds});
  final String text;
  final String draft;
  final String lang;
  final TextStyle? style;
  final ClipSound sound;
  final ValueListenable<Said?> said;
  final double seconds;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), space = RegExp(r'\s+');
    final runs = [
      for (final r in runsOf(text, lang))
        for (final w in r.text.trim().split(space))
          if (w.isNotEmpty) (w, r.lang),
    ];
    final mark = changed(draft.split(space), [for (final (w, _) in runs) w]);
    final on = TextStyle(background: Paint()..color = l.marker);
    final from = <int>[];
    var long = 0;
    for (final (w, _) in runs) {
      from.add(long);
      long += w.length + 1;
    }
    return Lit(
      sound: sound,
      said: said,
      seconds: seconds,
      text: runs.map((r) => r.$1).join(' '),
      touch: true,
      builder: (context, now) => Text.rich(
        TextSpan(children: [
          for (final (i, (w, tongue)) in runs.indexed) ...[
            if (now != null && now.start == from[i])
              TextSpan(text: w, style: TextStyle(color: l.onKey))
            else
              TextSpan(text: w, style: (mark[i] ? on : const TextStyle()).copyWith(color: tongue == lang ? null : tongueTone(tongue).word(l))),
            const TextSpan(text: ' '),
          ],
        ]),
        textDirection: way(lang),
        style: style ?? l.script,
      ),
    );
  }
}

/// Sounds of clips and the times of their words, fetched before they are
/// needed.
class _Sounds {
  _Sounds(this.teacher);
  final Teacher teacher;
  late final ClassRoom room = teacher.room;
  final _have = <String, Future<Uint8List>>{};
  final _times = <String, Future<List<int>>>{};

  Future<Uint8List> of(Piece p) => _have.putIfAbsent(p.id, () => room.hear(p.id, p.seconds)..ignore());

  /// The times of the words, if the server can tell them.
  Future<Said?> said(Piece p) async {
    if (p.at != null || !teacher.can('words')) return Said.of(p.draft, p.at);
    try {
      return Said.of(p.draft, await _times.putIfAbsent(p.id, () => room.times(p.id)..ignore()));
    } on ClassError catch (_) {
      unawaited(_times.remove(p.id));
      return null;
    }
  }

  void soon(Iterable<Piece> next) {
    for (final p in next) {
      of(p);
      said(p).ignore();
    }
  }

  bool has(Piece p) => _have.containsKey(p.id);
  void forget(Piece p) {
    _have.remove(p.id);
    _times.remove(p.id);
  }
}

/// What the pages of clips share: one after another, and its sound.
mixin OneByOne<T extends StatefulWidget> on State<T> {
  late final Teacher teacher = Scope.of(context).teacher;
  late final sound = ClipSound(enabled: Scope.of(context).sound, speed: teacher.keep.speed.value, loop: teacher.keep.loop.value);
  late final _sounds = _Sounds(teacher);

  /// When the words of the clip that is shown are said.
  final said = ValueNotifier<Said?>(null);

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
    said.dispose();
    super.dispose();
  }

  Future<void> _follow(Piece p, Uint8List flac) async {
    said.value = Said.of(p.draft, p.at) ?? Said.guess(p.draft, flac, p.seconds);
    final exact = await _sounds.said(p);
    if (exact != null && mounted && piece?.id == p.id) said.value = exact;
  }

  Future<void> hear({bool? play}) async {
    final p = piece;
    if (p == null) return sound.stop();
    setState(() {
      hearing = true;
      trouble = null;
      flac = null;
    });
    said.value = null;
    unawaited(sound.stop());
    try {
      final got = await _sounds.of(p);
      if (!mounted || piece?.id != p.id) return;
      setState(() {
        hearing = false;
        flac = got;
      });
      unawaited(_follow(p, got));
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
    if (mounted && await judgeNow(context, teacher, ids: [widget.p.id], yes: yes, note: why) && mounted) Navigator.pop(context, true);
  }

  Future<void> _edit() async {
    unawaited(sound.stop());
    final done = await openPage<bool>(context, CorrectPage(only: widget.p, judging: !(teacher.me?.isOwner ?? false) && !const [null, ''].contains(teacher.me?.id) && teacher.me!.id != widget.p.who));
    if (done == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _drop() async {
    if (!await sure(context, 'دا ټوټه پاکه کړئ؟', 'غږ او متن یې د تل لپاره پاکېږي.', 'پاکه یې کړئ') || !mounted) return;
    if (await attempt(context, () => teacher.room.leaveOut(widget.p.id)) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = widget.p, me = teacher.me, owner = me?.isOwner ?? false;
    final own = me == null || me.id.isEmpty || p.who == me.id, all = owner || teacher.may(Right.people);
    // While somebody else judges it, it is theirs.
    final busy = p.state == 'waiting' && p.busy != null && p.busy!.id != me?.id ? p.busy : null;
    final judge = busy == null && p.state != 'open' && (owner || (teacher.may(Right.judge) && !own && p.state == 'waiting'));
    final mine = busy == null && (owner || (own && p.state != 'yes') || judge);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Container(width: 44, height: 5, decoration: ShapeDecoration(color: l.line, shape: const StadiumBorder()))),
        const SizedBox(height: 16),
        if (all)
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
        SelectionArea(child: Marked(p.raw ?? p.draft, p.draft, lang: p.lang, sound: sound, said: said, seconds: p.seconds)),
        if (p.text != null && p.text != p.draft) ...[
          const SizedBox(height: 4),
          Text('سمّاع لیکلي وو: ${p.draft}', textDirection: way(p.lang), style: l.small.copyWith(fontSize: 14.5)),
        ],
        const SizedBox(height: 12),
        Marks(p, state: true),
        if (p.note != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice('مدیر ویلي: ${p.note}', tone: Tone.amber)),
        if (busy != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: Notice('همدا اوس یې ${busy.name} ګوري. پرېکړه به هغه وکړي.', tone: Tone.sky, icon: Icons.headphones_rounded)),
        const SizedBox(height: 18),
        if (judge) ...[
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
          if (mine && (owner || own)) ...[const SizedBox(width: 10), Dot(Icons.delete_outline_rounded, tip: 'پاکه یې کړئ', size: 50, ground: l.sunk, color: l.no, onTap: _drop)],
        ]),
      ]),
    );
  }
}

/// Why a yes or no came too late.
String tooLate(Late l) => switch (l.what) {
      'busy' => 'دا ټوټه همدا اوس ${l.name} ګوري. پرېکړه به هغه وکړي.',
      'yes' => 'دا ټوټه ${l.name} دمخه منلې وه. څه بدل نه شول.',
      'no' => 'دا ټوټه ${l.name} دمخه رد کړې وه. څه بدل نه شول.',
      _ => '${l.name} دا متن بیا سم کړی دی. نوی متن به بیا درشي.',
    };

/// Judges, and says so when somebody else was faster. False: nothing was done.
Future<bool> judgeNow(BuildContext context, Teacher teacher, {List<String> ids = const [], String? who, required bool yes, String note = ''}) async {
  ({int clips, List<Late> late})? got;
  if (!await attempt(context, () async => got = await teacher.room.judge(ids: ids, who: who, yes: yes, note: note))) return false;
  final late = got!.late;
  if (late.isNotEmpty && context.mounted) {
    toast(context, late.length == 1 && got!.clips == 0 ? tooLate(late.single) : '${digits(got!.clips)} ټوټې وشوې. ${digits(late.length)} نورې بل کتونکی ګوري، نو پر خپل ځای پاتې شوې.', icon: Icons.groups_rounded);
  }
  return got!.clips > 0;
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

  /// The word that is heard now, and its colour.
  TextRange? _lit;
  Color litColor = Colors.white;

  set lit(TextRange? r) {
    if (r == _lit) return;
    _lit = r;
    notifyListeners();
  }

  /// The language of every letter; null: that of the piece.
  List<String?> _of = [];
  TextStyle? Function(String lang)? paint;

  /// Takes a text with the marks of other languages in it.
  void load(String marked, String lang) {
    final runs = runsOf(marked, lang);
    text = plain(marked);
    _of = [for (final r in runs) for (var i = 0; i < r.text.length; i++) r.lang == lang ? null : r.lang];
    notifyListeners();
  }

  /// The text with the marks in it, as it goes to the server.
  String written(String lang) => marked(text, _of, lang);

  /// Only what is in the language of the piece.
  String get own => String.fromCharCodes([for (final (i, c) in text.codeUnits.indexed) _of[i] == null ? c : 32]);

  bool get mixed => _of.any((l) => l != null);

  String? at(int i) => i < _of.length ? _of[i] : null;

  /// From [from] to [to] something else is spoken; null: the language of the piece.
  void speak(int from, int to, String? lang) {
    for (var i = from; i < to; i++) {
      _of[i] = lang;
    }
    // A space belongs to the words around it, if they agree.
    for (var i = 0; i < _of.length; i++) {
      if (text[i].trim().isNotEmpty) continue;
      var j = i;
      while (j < _of.length && text[j].trim().isEmpty) {
        j++;
      }
      final before = i == 0 ? null : _of[i - 1], after = j == _of.length ? null : _of[j];
      for (; i < j; i++) {
        _of[i] = before == after ? before : null;
      }
    }
    notifyListeners();
  }

  /// The languages stay with their letters while the text is written.
  @override
  set value(TextEditingValue now) {
    final a = text, b = now.text;
    if (a != b) {
      var i = 0, j = 0;
      while (i < a.length && i < b.length && a[i] == b[i]) {
        i++;
      }
      while (j < a.length - i && j < b.length - i && a[a.length - 1 - j] == b[b.length - 1 - j]) {
        j++;
      }
      final before = i == 0 ? null : _of[i - 1], after = j == 0 ? null : _of[a.length - j];
      final between = b.substring(i, b.length - j);
      // Inside another language, or a word of it that goes on.
      final same = before != null && (before == after || (a[i - 1].trim().isNotEmpty && between.isNotEmpty && between[0].trim().isNotEmpty));
      _of = [..._of.take(i), for (var k = 0; k < between.length; k++) same ? before : null, ..._of.skip(a.length - j)];
    }
    super.value = now;
  }

  static final _word = RegExp(r'[^\s،؛؟!.,:«»()"]+');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final lit = _lit != null && _lit!.end <= text.length ? _lit : null;
    if (doubt.isEmpty && odd.isEmpty && !mixed && lit == null) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final spans = <TextSpan>[];
    var from = 0;
    void add(int a, int b, TextStyle? s) {
      while (a < b) {
        var j = a;
        bool on(int i) => lit != null && i >= lit.start && i < lit.end;
        while (j < b && _of[j] == _of[a] && on(j) == on(a)) {
          j++;
        }
        final tongue = on(a) ? TextStyle(color: litColor) : (_of[a] == null ? null : paint?.call(_of[a]!));
        spans.add(TextSpan(text: text.substring(a, j), style: tongue?.merge(s) ?? s));
        a = j;
      }
    }

    for (final m in _word.allMatches(text)) {
      final w = m[0]!, bad = odd.contains(w), unsure = doubt.contains(w);
      if (!bad && !unsure) continue;
      add(from, m.start, null);
      add(
        m.start,
        m.end,
        TextStyle(decoration: TextDecoration.underline, decorationColor: bad ? oddColor : doubtColor, decorationStyle: bad ? TextDecorationStyle.wavy : TextDecorationStyle.dotted, decorationThickness: bad ? 1.6 : 2.4),
      );
      from = m.end;
    }
    add(from, text.length, null);
    return TextSpan(style: style, children: spans);
  }

  /// Puts [s] where the cursor is.
  void put(String s) {
    final at = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    value = TextEditingValue(text: text.replaceRange(at.start, at.end, s), selection: TextSelection.collapsed(offset: at.start + s.length));
  }

  void swap(String word, String better) {
    // One after another, from the end, so that the languages keep their places.
    for (final m in _word.allMatches(text).toList().reversed) {
      if (m[0] == word) value = TextEditingValue(text: text.replaceRange(m.start, m.end, better), selection: TextSelection.collapsed(offset: m.start + better.length));
    }
  }
}

/// Letters many keyboards do not have.
const _letters = {
  'ps': ['ښ', 'ږ', 'ځ', 'څ', 'ټ', 'ډ', 'ړ', 'ڼ', 'ګ', 'ې', 'ۍ', 'ئ', 'ي', 'ی'],
  'fa': ['پ', 'چ', 'ژ', 'گ', 'ک', 'ی', 'ئ', 'آ'],
  'ar': ['ة', 'ى', 'أ', 'إ', 'آ', 'ؤ', 'ئ', 'ء'],
  'en': ["'"],
};

/// Marks of the sentence.
const _signs = ['،', '؟', '!', '.', '؛', ':', '«', '»'];
const _signsEn = [',', '?', '!', '.', ';', ':', '"'];

/// Writes down what is heard, clip after clip. With [only] it is one clip, to
/// be mended.
class CorrectPage extends StatefulWidget {
  const CorrectPage({super.key, this.only, this.from, this.judging = false});

  /// Somebody else's piece, by whoever may judge it.
  final bool judging;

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
  String? _typed;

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
      // Those of the same files that were sent before: one may go back to them.
      final done = got.isEmpty ? const <Piece>[] : (await teacher.room.clips(const ['waiting', 'yes', 'no'], who: teacher.myself, n: 200)).clips;
      if (!mounted) return;
      setState(() {
        _order([for (final p in got) if (p.id != _left?.id) p], [for (final p in done) if (p.kind != 'read') p]);
        final from = pieces!.indexWhere((p) => p.id == widget.from), first = pieces!.indexWhere(_open);
        at = from >= 0 ? from : (first >= 0 ? first : pieces!.length);
      });
      _show();
    } on ClassError catch (e) {
      if (mounted) setState(() => trouble = e.message);
    }
  }

  /// Which file a piece belongs to.
  var _file = <String, Batch>{};

  void _order(List<Piece> open, List<Piece> done) {
    final files = [for (final b in batches(open, done)) if (b.open.isNotEmpty) b];
    pieces = [for (final b in files) ...b.all];
    _file = {for (final b in files) for (final p in b.all) p.id: b};
  }

  /// Sent from this page. They stay where they were, and can be seen again.
  final _sent = <String>{};

  bool _open(Piece p) => p.state == 'open' && !_sent.contains(p.id);
  int get _still => pieces!.where(_open).length;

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
    final now = _text.written(_lang);
    if (now == (p.raw ?? p.draft) && _lang == p.lang) {
      if (!teacher.writing.containsKey(p.id)) teacher.drafts.remove(p.id);
    } else {
      teacher.drafts[p.id] = (text: now, lang: _lang);
    }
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
    setState(() {
      pieces!.add(to);
      _file[to.id] = batches([to]).first;
      at = pieces!.length - 1;
    });
    _show();
  }

  void _show() {
    final p = piece;
    final begun = p == null ? null : teacher.drafts[p.id];
    if (p != null) _lang = begun?.lang ?? p.lang;
    _odd = const [];
    _spelt = '';
    _typed = null;
    _cutting = false;
    final words = (p?.draft ?? '').split(' ');
    _text
      ..doubt = {if (p != null) for (final i in p.doubt) if (i < words.length) words[i]}
      ..odd = const {}
      ..load(p == null ? '' : begun?.text ?? p.raw ?? p.draft, _lang);
    trouble = null;
    unawaited(hear());
    if (mounted) setState(() {});
  }

  /// The field also tells of every word that is lit.
  void _changed() {
    if (_text.text == _typed) return;
    _typed = _text.text;
    _spellSoon();
  }

  void _spellSoon() {
    if (!teacher.can('spell') || _lang == 'en' || _text.text == _spelt) return;
    _spelling?.cancel();
    _spelling = Timer(const Duration(milliseconds: 700), _spell);
  }

  Future<void> _spell() async {
    final text = _spelt = _text.text, own = _text.own;
    if (own.trim().isEmpty) return;
    try {
      final odd = await teacher.room.spell(own, _lang);
      if (!mounted || _text.text != text) return;
      setState(() => _odd = odd);
      _text.mark(odd: {for (final o in odd) o.word});
    } on ClassError catch (_) {} // the text can be sent without it
  }

  void _next() {
    if (widget.only != null) return Navigator.of(context).pop(true);
    // The next one that is open; then those that were passed over.
    final all = pieces!, from = at;
    at = all.length;
    for (var k = 0; k < all.length; k++) {
      final i = (from + k) % all.length;
      if (_open(all[i])) {
        at = i;
        break;
      }
    }
    _show();
    if (at == all.length && _done > 0) party(context);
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
      teacher.mended = await teacher.room.write(p.id, _text.written(_lang), _lang);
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
    final text = _text.written(_lang), lang = _lang;
    if (!_open(p) && text == (p.raw ?? p.draft) && lang == p.lang) return _next(); // it is there already
    if (text.trim().isEmpty || _numbers.hasMatch(text)) {
      setState(() => trouble = text.trim().isEmpty ? 'لومړی متن ولیکئ.' : 'عددونه په کلمو ولیکئ.');
      return;
    }
    HapticFeedback.lightImpact();
    if (_sent.add(p.id) && p.state == 'open') _done++;
    final room = teacher.room, of = teacher; // also when this page is left
    of.drafts[p.id] = (text: text, lang: lang);
    of.writing[p.id] = () async {
      try {
        final now = await room.write(p.id, text, lang);
        if (of.drafts[p.id] == (text: text, lang: lang)) of.drafts.remove(p.id);
        final i = pieces!.indexWhere((o) => o.id == p.id);
        if (i >= 0) pieces![i] = p.now(now);
        if (mounted) setState(() {});
      } on ClassError catch (e) {
        of.drafts[p.id] = (text: text, lang: lang);
        if (!mounted) return;
        if (piece?.id != p.id) _note();
        if (_sent.remove(p.id) && p.state == 'open') _done--;
        at = pieces!.indexWhere((o) => o.id == p.id);
        _show();
        setState(() => trouble = e.message);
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
    pieces!.removeAt(at);
    _sounds.forget(p);
    teacher.drafts.remove(p.id);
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
    pieces![at] = p.now(now!);
    _cutting = false;
    unawaited(hear());
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), p = piece;
    _text
      ..doubtColor = l.dark ? Tone.amber.light : Tone.amber.deep
      ..oddColor = l.no
      ..litColor = l.onKey
      ..paint = (lang) => TextStyle(color: tongueTone(lang).word(l), backgroundColor: tongueTone(lang).veil(l));
    final settled = p != null && p.state == 'yes' && !widget.judging && !(teacher.me?.isOwner ?? false);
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
          widget.only != null || p == null ? 'متن سمول' : '${digits(_still)} ټوټې پاتې',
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
                        Expanded(flex: 2, child: Cta('پاکه یې کړئ', key: const Key('clip-skip'), icon: Icons.delete_outline_rounded, kind: Kind.plain, onTap: _busy || settled || (widget.judging && !(teacher.me?.isOwner ?? false)) ? null : _leave)),
                        const SizedBox(width: 10),
                        Expanded(flex: 4, child: Cta('سم دی، ولېږئ', key: const Key('clip-send'), icon: Icons.check_rounded, busy: _busy, onTap: settled ? null : _send)),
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
      if (widget.only == null && !_open(p))
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Notice(p.state == 'yes' && !(teacher.me?.isOwner ?? false) ? 'دا ټوټه مدیر منلې ده؛ نور نه بدلېږي.' : 'دا ټوټه مو لېږلې ده. که غلطي پکې وي، سمه یې کړئ او بیا یې ولېږئ.', tone: Tone.leaf, icon: Icons.check_circle_rounded),
        ),
      // Above the text, where it is seen while one writes.
      if (trouble != null) Padding(padding: const EdgeInsets.only(top: 14), child: Notice(trouble, again: _sounds.has(p) ? null : hear)),
      const SizedBox(height: 14),
      Leaf(
        pad: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Pick<String>(value: _lang, of: tongues(), tone: Tone.violet, onPick: (v) {
            setState(() => _lang = v);
            _spelt = '';
            _spellSoon();
          }),
          if (_brushes.length > 1) _several(l),
          const SizedBox(height: 10),
          ValueListenableBuilder(
            valueListenable: _text,
            builder: (context, v, field) => Lit(sound: sound, said: said, seconds: p.seconds, text: v.text, builder: (context, now) {
              // After this picture: the field may not change while it is built.
              if (now != _text._lit) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _text.lit = now : null);
              return field!;
            }),
            child: TextField(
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
          ),
          _keys(l, _letters[_lang]!, l.sunk),
          _keys(l, _lang == 'en' ? _signsEn : _signs, Tone.amber.veil(l)),
          Row(children: [
            Expanded(child: Text('عددونه په کلمو: «شل»، نه «۲۰»', style: l.small)),
            if (_text.text != p.draft)
              TextButton.icon(
                onPressed: () => setState(() => _text.load(p.draft, _lang)),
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
    ]);
  }

  /// Small keys for what many keyboards do not have. The field stays open.
  Widget _keys(Look l, List<String> all, Color ground) => TextFieldTapRegion(
        child: SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final s in all)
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
                    decoration: ShapeDecoration(color: ground, shape: Look.round(15)),
                    child: ExcludeSemantics(child: Text(s, textScaler: TextScaler.noScaling, style: l.title.copyWith(fontSize: 18, height: 1.4))),
                  ),
                ),
              ),
          ]),
        ),
      );

  /// The languages a part of the text can be in. An older server takes no
  /// English letters inside another language.
  List<String> get _brushes => teacher.can('mix') ? languages.keys.toList() : (_lang == 'en' ? const [] : const ['ps', 'fa', 'ar']);

  /// More than one language in this piece: for the words that are chosen, or
  /// word by word on a page of its own.
  Widget _several(Look l) => ListenableBuilder(
        listenable: _text,
        builder: (context, _) {
          final s = _text.selection, some = s.isValid && !s.isCollapsed;
          return TextFieldTapRegion(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: some
                  ? Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text('دا ټاکلې برخه:', style: l.small),
                      for (final b in _brushes)
                        Chip2(tongues()[b]!.$1, key: Key('part-$b'), tone: tongueTone(b), on: (_text.at(s.start) ?? _lang) == b, onTap: () => _text.speak(s.start, s.end, b == _lang ? null : b)),
                    ])
                  : Row(children: [
                      Expanded(
                        child: _text.mixed
                            ? Wrap(spacing: 6, runSpacing: 6, children: [for (final t in languagesIn(_text.written(_lang), _lang)) Tag(tongues()[t]!.$1, tone: tongueTone(t))])
                            : Text('په منځ کې بله ژبه هم شته؟', style: l.small),
                      ),
                      TextButton.icon(key: const Key('mix'), onPressed: _mix, icon: const Icon(Icons.brush_rounded, size: 18), label: const Text('ګډې ژبې')),
                    ]),
            ),
          );
        },
      );

  Future<void> _mix() async {
    _focus.unfocus();
    final words = RegExp(r'\S+').allMatches(_text.text).toList();
    if (words.isEmpty) return;
    var brush = _brushes.firstWhere((b) => b != _lang && b == 'ar', orElse: () => _brushes.firstWhere((b) => b != _lang));
    var last = -1;
    await choose<void>(
      context,
      title: 'هره کلمه په کومه ژبه ده؟',
      text: 'لومړی ژبه وټاکئ، بیا د هغې پر کلمو ټک کړئ. د ډېرو کلمو لپاره پر لومړۍ ټک کړئ، او وروستۍ اوږده ونیسئ.',
      of: (context) => [
        StatefulBuilder(builder: (context, again) {
          final l = Look.of(context);
          void speak(int a, int b, String lang) => again(() => _text.speak(words[a].start, words[b].end, lang == _lang ? null : lang));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final b in _brushes) Chip2(tongues()[b]!.$1, key: Key('brush-$b'), icon: Icons.brush_rounded, tone: tongueTone(b), on: b == brush, onTap: () => again(() => brush = b)),
            ]),
            const SizedBox(height: 16),
            Directionality(
              textDirection: way(_lang),
              child: Wrap(spacing: 7, runSpacing: 8, children: [
                for (final (i, w) in words.indexed)
                  Builder(builder: (context) {
                    final tongue = _text.at(w.start) ?? _lang, tone = tongueTone(tongue);
                    return GestureDetector(
                      key: Key('word-$i'),
                      onTap: () {
                        speak(i, i, tongue == brush ? _lang : brush);
                        last = i;
                      },
                      onLongPress: () => last < 0 ? speak(i, i, brush) : speak(math.min(i, last), math.max(i, last), brush),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: ShapeDecoration(color: tongue == _lang ? l.sunk : tone.veil(l), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: tongue == _lang ? l.line : tone.word(l)))),
                        child: Text(w[0]!, style: l.body.copyWith(fontSize: 18, color: tongue == _lang ? l.ink : tone.word(l))),
                      ),
                    );
                  }),
              ]),
            ),
          ]);
        }),
        Cta('سمه ده', key: const Key('mix-ok'), icon: Icons.check_rounded, onTap: () => Navigator.pop(context)),
      ],
    );
    if (mounted) setState(() {});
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
        action: Column(mainAxisSize: MainAxisSize.min, children: [
          if (pieces!.isNotEmpty) ...[
            Cta('وروستۍ ټوټه بیا وګورئ', key: const Key('again'), icon: Icons.undo_rounded, kind: Kind.soft, onTap: () {
              final last = pieces!.lastIndexWhere((p) => _sent.contains(p.id));
              at = last < 0 ? pieces!.length - 1 : last;
              _show();
            }),
            const SizedBox(height: 10),
          ],
          Cta('بېرته', kind: Kind.plain, onTap: () => Navigator.of(context).pop(true)),
        ]),
      ),
    );
  }
}
