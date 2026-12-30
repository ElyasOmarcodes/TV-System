import 'dart:async';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/said.dart';
import '../core/teacher.dart';
import '../core/voice.dart';
import 'files.dart';
import 'kit.dart';
import 'lit.dart';
import 'look.dart';
import 'motion.dart';
import 'pieces.dart';
import 'scope.dart';
import 'words.dart';

// ---------------------------------------------------------------- files and radio
/// Lets somebody choose sounds. Empty: nothing was chosen.
Future<List<XFile>> pickSounds(BuildContext context, {bool one = false}) async {
  final phone = defaultTargetPlatform == TargetPlatform.android && !kIsWeb;
  final types = phone
      ? const XTypeGroup(label: 'غږونه', mimeTypes: ['audio/*', 'video/*'])
      : const XTypeGroup(
          label: 'غږونه او ویډیوګانې',
          extensions: ['mp3', 'm4a', 'aac', 'ogg', 'opus', 'oga', 'wav', 'flac', 'wma', 'amr', '3gp', 'mp4', 'mkv', 'webm', 'mov', 'avi'],
        );
  try {
    if (!one) return await openFiles(acceptedTypeGroups: [types]);
    final f = await openFile(acceptedTypeGroups: [types]);
    return [?f];
  } catch (e) {
    debugPrint('files: $e');
    if (context.mounted) toast(context, 'فایل پرانیستل نه شو. بل یې وازمویئ.', icon: Icons.error_outline_rounded);
    return const [];
  }
}

/// Files, their language, and their text if somebody has it.
class FilesPage extends StatefulWidget {
  const FilesPage({super.key});

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  late final Teacher _teacher = Scope.of(context).teacher;
  final _files = <XFile>[];
  final _text = TextEditingController();
  String _lang = '';
  bool _have = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final got = await pickSounds(context);
    if (got.isNotEmpty && mounted) {
      setState(() {
        _files.addAll(got);
        if (_files.length > 1) _have = false;
      });
    }
  }

  void _send() {
    for (final f in _files) {
      _teacher.send(f, f.name.isEmpty ? 'فایل' : f.name, langs: [if (_lang.isNotEmpty) _lang], text: _have ? _text.text.trim() : '');
    }
    toast(context, _files.length == 1 ? 'فایل لېږل کېږي.' : '${digits(_files.length)} فایلونه لېږل کېږي.', icon: Icons.upload_rounded);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Stage(
      'فایل راوړئ',
      tone: Tone.sea,
      wide: 640,
      foot: _files.isEmpty ? null : Cta('ولېږئ', key: const Key('files-send'), icon: Icons.upload_rounded, tone: Tone.sea, onTap: _have && _text.text.trim().isEmpty ? null : _send),
      body: Pages([
        Leaf(
          key: const Key('pick'),
          onTap: _pick,
          ground: Tone.sea.veil(l),
          child: Row(children: [
            const Gem(Icons.audio_file_rounded, Tone.sea, size: 58),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_files.isEmpty ? 'فایل وټاکئ' : 'نور هم زیات کړئ', style: l.head),
                Text('غږ یا ویډیو، هر یو تر ۹۰ دقیقو. څو یې یو ځای هم ټاکلای شئ.', style: l.small.copyWith(fontSize: 14.5)),
              ]),
            ),
          ]),
        ),
        for (final (i, f) in _files.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Rise(
              i,
              child: Leaf(
                round: 22,
                pad: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
                child: Row(children: [
                  Icon(Icons.graphic_eq_rounded, color: Tone.sea.word(l)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(f.name.isEmpty ? 'فایل' : f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.body)),
                  IconButton(tooltip: 'لرې یې کړئ', onPressed: () => setState(() => _files.removeAt(i)), icon: Icon(Icons.close_rounded, color: l.dim)),
                ]),
              ),
            ),
          ),
        if (_files.isEmpty) ...[
          const Part('کوم غږونه تر ټولو ښه دي؟'),
          const Rows([
            Row2(icon: Icons.record_voice_over_rounded, tone: Tone.leaf, title: 'پاکې خبرې', text: 'مرکې، خبرونه، درسونه، کیسې'),
            Row2(icon: Icons.groups_rounded, tone: Tone.sky, title: 'رنګارنګ خلک', text: 'ښځې، نارینه، سیمې او لهجې'),
            Row2(icon: Icons.music_off_rounded, tone: Tone.coral, title: 'سندرې نه', text: 'په سندرو کې خبرې نه اورېدل کېږي'),
            Row2(icon: Icons.lock_rounded, tone: Tone.violet, title: 'شخصي غږونه نه', text: 'هغه چې خاوند یې اجازه نه وي درکړې'),
          ]),
        ],
        if (_files.isNotEmpty) ...[
          const Part('په کومه ژبه دي؟'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip2('سمّاع دې پخپله ومومي', icon: Icons.auto_awesome_rounded, on: _lang.isEmpty, tone: Tone.sea, onTap: () => setState(() => _lang = '')),
            for (final e in languages.entries) Chip2(e.value, on: _lang == e.key, tone: Tone.sea, onTap: () => setState(() => _lang = e.key)),
          ]),
          if (_files.length == 1 && _teacher.can('text')) ...[
            const SizedBox(height: 20),
            Rows([
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                value: _have,
                onChanged: (v) => setState(() => _have = v),
                title: Text('متن یې هم لرم', style: l.title),
                subtitle: Text('سمّاع به ستاسو متن پر غږ برابر کړي، او تاسو به لږ لیکئ.', style: l.small),
              ),
              if (_have)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: TextField(
                    key: const Key('files-text'),
                    controller: _text,
                    minLines: 5,
                    maxLines: 14,
                    onChanged: (_) => setState(() {}),
                    style: l.body.copyWith(fontSize: 17, height: 1.9),
                    decoration: const InputDecoration(hintText: 'ټول هغه څه چې په فایل کې ویل کېږي، دلته پېسټ کړئ.'),
                  ),
                ),
            ]),
          ],
        ],
      ]),
    );
  }
}

/// Some pieces of radio that are ready to be corrected.
Future<void> bringRadio(BuildContext context, Teacher teacher) async {
  var lang = '';
  var n = 10;
  final go = await choose<bool>(
    context,
    title: 'د راډیو غږونه',
    text: 'لنډې ټوټې، چې سمّاع پکې شک لري. ستاسو سمون یې ډېر ګټور دی.',
    of: (context) => [
      StatefulBuilder(
        builder: (context, again) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            Chip2('هره ژبه', on: lang.isEmpty, tone: Tone.sky, onTap: () => again(() => lang = '')),
            for (final e in languages.entries) Chip2(e.value, on: lang == e.key, tone: Tone.sky, onTap: () => again(() => lang = e.key)),
          ]),
          const SizedBox(height: 16),
          Pick<int>(value: n, tone: Tone.sky, of: {for (final k in const [5, 10, 20, 30]) k: (digits(k), null)}, onPick: (v) => again(() => n = v)),
        ]),
      ),
      const SizedBox(height: 4),
      Cta('راوړئ', key: const Key('radio-go'), icon: Icons.radio_rounded, tone: Tone.sky, onTap: () => Navigator.pop(context, true)),
    ],
  );
  if (go != true || !context.mounted) return;
  toast(context, 'د راډیو ټوټې راځي…', icon: Icons.radio_rounded);
  if (await attempt(context, () => teacher.room.moreRadio(n, lang: lang.isEmpty ? null : lang)) && context.mounted) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await openPage<void>(context, const CorrectPage());
  }
  unawaited(teacher.refresh());
}

/// All ways to bring sound.
Future<void> bring(BuildContext context, Teacher teacher) async {
  final me = teacher.me, open = me?.open.clips ?? 0;
  final to = await choose<Widget Function()?>(
    context,
    title: 'څه به کوئ؟',
    of: (context) {
      Widget way(IconData icon, Tone tone, String title, String text, Widget Function()? page, {Key? key}) => Leaf(
            key: key,
            flat: true,
            ground: tone.veil(Look.of(context)),
            round: 24,
            pad: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            onTap: () => Navigator.pop(context, page ?? _radio),
            child: Row(children: [
              Gem(icon, tone),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Look.of(context).title),
                  Text(text, style: Look.of(context).small),
                ]),
              ),
            ]),
          );
      return [
        if (open > 0) way(Icons.edit_note_rounded, Tone.violet, 'متن سم کړئ', '${digits(open)} ټوټې په تمه دي', () => const PiecesPage()),
        way(Icons.mic_rounded, Tone.rose, 'غږ ثبت کړئ', 'خپلې خبرې، په خپله لهجه', () => const RecordPage(), key: const Key('record-open')),
        if (teacher.can('read')) way(Icons.menu_book_rounded, Tone.amber, 'جملې ولولئ', 'لیکلې جملې په لوړ غږ', () => const ReadPage(), key: const Key('read-open')),
        way(Icons.audio_file_rounded, Tone.sea, 'فایل راوړئ', 'مرکه، بیان، خبر یا ویډیو', () => const FilesPage(), key: const Key('files-open')),
        if (me?.radio ?? false) way(Icons.radio_rounded, Tone.sky, 'د راډیو غږونه', 'لنډې ټوټې چې چمتو دي', null, key: const Key('radio')),
      ];
    },
  );
  if (to == null || !context.mounted) return;
  if (to == _radio) return bringRadio(context, teacher);
  await openPage<void>(context, to());
  unawaited(teacher.refresh());
}

Widget _radio() => const SizedBox();

/// A sound on its way.
class OnItsWay extends StatelessWidget {
  const OnItsWay(this.s, {super.key});
  final Sending s;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), teacher = Scope.of(context).teacher;
    final part = digits((s.part * 100).round());
    final (icon, tone) = switch (s.state) {
      SendState.done => (Icons.check_circle_rounded, Tone.leaf),
      SendState.failed => (Icons.error_rounded, Tone.rose),
      _ => sourceMark(s.mic ? (s.read == null ? 'mic' : 'read') : 'file'),
    };
    final text = switch (s.state) {
      SendState.sending => 'لېږل کېږي… $part٪',
      SendState.hearing => s.part == 0 ? 'سمّاع ته ورسېد، په نوبت کې دی…' : 'سمّاع یې اوري او لیکي… $part٪',
      SendState.done => s.read != null ? 'جمله ورسېده' : '${digits(s.clips)} ټوټې چمتو شوې؛ اوس یې متن سم کړئ',
      SendState.failed => s.error ?? 'ونه شو',
    };
    return Leaf(
      round: 24,
      pad: const EdgeInsetsDirectional.fromSTEB(14, 11, 8, 11),
      onTap: s.state == SendState.done && s.read == null ? () => openPage<void>(context, const PiecesPage()).then((_) => teacher.refresh()) : null,
      child: Row(children: [
        Icon(icon, size: 28, color: tone.word(l)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.label),
            Text(text, style: l.small),
            if (s.busy) ...[const SizedBox(height: 8), Meter(s.state == SendState.hearing && s.part == 0 ? null : s.part, tall: 6, tone: tone)],
          ]),
        ),
        if (s.state == SendState.failed && s.again) TextButton(onPressed: () => teacher.retry(s), child: const Text('بیا یې ولېږئ')),
        if (!s.busy)
          IconButton(
            tooltip: 'له لېسته یې لرې کړئ',
            onPressed: () async {
              if (s.state == SendState.failed && s.mic && !await sure(context, 'دا ثبت لرې کړئ؟', 'لا نه دی استول شوی؛ بیرته نه راځي.', 'لرې یې کړئ')) return;
              teacher.drop(s);
            },
            icon: Icon(Icons.close_rounded, size: 20, color: l.dim),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- the microphone
/// The recording that a page holds, and its microphone.
mixin _Records<T extends StatefulWidget> on State<T> {
  late final Teacher teacher = Scope.of(context).teacher;
  late VoiceRecording voice = VoiceRecording(teacher.microphone());
  late final player = ClipSound(enabled: Scope.of(context).sound);

  @override
  void initState() {
    super.initState();
    (voice, player); // made now: they are needed to the end, whatever comes
  }

  @override
  void dispose() {
    voice.dispose();
    player.dispose();
    super.dispose();
  }

  void renew() => setState(() {
        voice.dispose();
        voice = VoiceRecording(teacher.microphone());
      });
}

/// The living ball: it swells with the voice.
class _Ear extends StatelessWidget {
  const _Ear(this.v, {required this.tone, required this.onTap, this.size = 250, super.key});
  final VoiceRecording v;
  final Tone tone;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final on = v.state == VoiceState.on;
    return Press(
      label: on ? 'ودروئ' : 'ثبت پیل کړئ',
      onTap: onTap,
      deep: 0.06,
      child: Orb(
        size: size,
        level: on ? v.level : 0,
        colors: on ? const [Color(0xFFFF7A5C), Color(0xFFE02D5F), Color(0xFFFFC14D)] : [tone.light, tone.deep, Look.of(context).accent.silk[3]],
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          transitionBuilder: (c, t) => ScaleTransition(scale: t, child: c),
          child: Icon(on ? Icons.pause_rounded : Icons.mic_rounded, key: ValueKey(on), size: size * 0.3, color: Colors.white),
        ),
      ),
    );
  }
}

/// What somebody could talk about, who does not know what to say.
const _topics = [
  (Icons.wb_sunny_rounded, Tone.amber, 'نن مو له سهاره تر اوسه څه وکړل؟'),
  (Icons.location_city_rounded, Tone.sky, 'د خپل کلي یا ښار په اړه وغږېږئ.'),
  (Icons.auto_stories_rounded, Tone.violet, 'یوه پخوانۍ کیسه یا متل ووایئ.'),
  (Icons.work_rounded, Tone.sea, 'خپله مشغولا او دنده بیان کړئ.'),
  (Icons.restaurant_rounded, Tone.coral, 'یو خواږه څنګه پخېږي؟ ګام په ګام یې ووایئ.'),
  (Icons.child_care_rounded, Tone.rose, 'د ماشومتوب یوه خاطره ووایئ.'),
  (Icons.newspaper_rounded, Tone.slate, 'د نن خبرونه په خپلو خبرو کې ووایئ.'),
  (Icons.grass_rounded, Tone.leaf, 'د خپلې سیمې د هوا او کروندو په اړه وغږېږئ.'),
  (Icons.sports_soccer_rounded, Tone.orchid, 'د هغې لوبې په اړه وغږېږئ چې خوښه مو ده.'),
  (Icons.flight_rounded, Tone.sky, 'یو سفر بیان کړئ چې هېڅ مو نه هېرېږي.'),
];

/// One's own words, as long as one likes.
class RecordPage extends StatefulWidget {
  const RecordPage({super.key});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> with _Records {
  int _topic = math.Random().nextInt(_topics.length);
  String _lang = '';
  bool _packing = false;

  Future<void> _again() async {
    if (voice.length.inSeconds > 5 && !await sure(context, 'دا ثبت پرېږدئ؟', 'غږ به پاک شي او له سره به یې ثبتوئ.', 'پاک یې کړئ')) return;
    if (mounted) renew();
  }

  Future<void> _tap() async {
    unawaited(HapticFeedback.mediumImpact());
    switch (voice.state) {
      case VoiceState.off:
        await voice.start();
      case VoiceState.failed:
        renew();
        await voice.start();
      case VoiceState.on:
        await voice.pause();
      case VoiceState.paused:
        await voice.resume();
      case VoiceState.done:
    }
  }

  Future<void> _send() async {
    setState(() => _packing = true);
    await voice.stop();
    await teacher.sendVoice(voice, langs: [if (_lang.isNotEmpty) _lang]);
    if (!mounted) return;
    toast(context, 'غږ لېږل کېږي. چې چمتو شو، متن یې سم کړئ.', icon: Icons.upload_rounded);
    Navigator.of(context).pop();
  }

  Future<void> _back(bool popped, Object? _) async {
    if (popped || _packing) return;
    if (await sure(context, 'له ثبت څخه ووځئ؟', 'ثبت شوی غږ به پاک شي.', 'وځم') && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: voice,
        builder: (context, _) {
          final l = Look.of(context);
          final on = voice.state == VoiceState.on, some = voice.length.inMilliseconds > 0;
          final deaf = on && voice.length.inSeconds >= 4 && voice.peak < 0.25;
          final bad = deaf || voice.state == VoiceState.failed;
          final (icon, tone, topic) = _topics[_topic];
          return PopScope(
            canPop: !some || _packing,
            onPopInvokedWithResult: _back,
            child: Stage(
              'غږ ثبت کړئ',
              tone: Tone.rose,
              wide: 640,
              foot: !some
                  ? null
                  : Row(children: [
                      Expanded(flex: 2, child: Cta('له سره', icon: Icons.replay_rounded, kind: Kind.plain, onTap: _packing ? null : _again)),
                      const SizedBox(width: 10),
                      Expanded(
                          flex: 3, child: Cta('بس، ولېږئ', key: const Key('record-send'), icon: Icons.send_rounded, busy: _packing, onTap: voice.length.inSeconds < 3 ? null : _send)),
                    ]),
              body: Pages([
                Leaf(
                  pad: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
                  child: Row(children: [
                    Gem(icon, tone),
                    const SizedBox(width: 14),
                    Expanded(child: Swap(Text(topic, key: ValueKey(_topic), style: l.title))),
                    Dot(Icons.casino_rounded, tip: 'بله موضوع', ground: l.sunk, onTap: () => setState(() => _topic = (_topic + 1) % _topics.length)),
                  ]),
                ),
                const SizedBox(height: 26),
                Center(
                  child: Text(clock(voice.length), textDirection: TextDirection.ltr, textScaler: TextScaler.noScaling, style: l.huge.copyWith(fontSize: 50, fontWeight: FontWeight.w300, height: 1.2)),
                ),
                Center(child: _Ear(voice, key: const Key('record'), tone: Tone.rose, onTap: _packing || voice.state == VoiceState.done ? null : _tap)),
                const SizedBox(height: 6),
                Text(
                  switch (voice.state) {
                    VoiceState.off => 'ټک یې کړئ او خبرې پیل کړئ',
                    VoiceState.on => deaf ? 'غږ مو نه اورېدل کېږي. مایکروفون ته نږدې شئ.' : 'اورم… د درېدو لپاره بیا ټک کړئ',
                    VoiceState.paused => 'درېدلی دی. دوام ورکړئ، یا یې ولېږئ.',
                    VoiceState.done => '۲۰ دقیقې پوره شوې. اوس یې ولېږئ.',
                    VoiceState.failed => voice.error ?? '',
                  },
                  textAlign: TextAlign.center,
                  style: l.title.copyWith(color: bad ? l.no : l.ink),
                ),
                const SizedBox(height: 24),
                Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                  Chip2('ژبه پخپله', icon: Icons.auto_awesome_rounded, on: _lang.isEmpty, tone: Tone.rose, onTap: () => setState(() => _lang = '')),
                  for (final e in languages.entries) Chip2(e.key == 'fa' ? 'دري' : e.value, on: _lang == e.key, tone: Tone.rose, onTap: () => setState(() => _lang = e.key)),
                ]),
                const SizedBox(height: 18),
                Text('غږ مو یوازې د سمّاع د زده کړې لپاره ساتل کېږي، او مدیر یې اورېدلای شي.', textAlign: TextAlign.center, style: l.small),
              ]),
            ),
          );
        },
      );
}

// ---------------------------------------------------------------- reading aloud
/// Sentences one after another: read, send, next. The text is known already,
/// so nothing has to be corrected.
class ReadPage extends StatefulWidget {
  const ReadPage({super.key});

  @override
  State<ReadPage> createState() => _ReadPageState();
}

class _ReadPageState extends State<ReadPage> with _Records {
  List<Line>? _lines;
  int _at = 0;
  int _of = 0;
  int _sent = 0;
  String _lang = '';
  String? _trouble;
  bool _busy = false;
  final _mine = <Sending>[];

  @override
  void initState() {
    super.initState();
    teacher.addListener(_look);
    _load();
  }

  @override
  void dispose() {
    _said.dispose();
    teacher.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _trouble = null;
      _lines = null;
    });
    try {
      final got = await teacher.room.lines(n: 40, lang: _lang);
      if (!mounted) return;
      final sent = {for (final s in _mine) if (s.state != SendState.failed) s.read?.text};
      setState(() {
        _lines = [for (final l in got.lines) if (!sent.contains(l.text)) l];
        _of = got.of;
        _at = 0;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => _trouble = e.message);
    }
  }

  Line? get _line => _lines == null || _at >= _lines!.length ? null : _lines![_at];

  Future<void> _tap() async {
    unawaited(HapticFeedback.mediumImpact());
    unawaited(player.stop());
    switch (voice.state) {
      case VoiceState.off:
        await voice.start();
      case VoiceState.failed || VoiceState.paused || VoiceState.done:
        renew();
        await voice.start();
      case VoiceState.on:
        await voice.pause();
    }
  }

  /// When the words of one's own reading are said; only its sound tells it.
  final _said = ValueNotifier<Said?>(null);

  Future<void> _hearOwn() async {
    final flac = await voice.pack();
    if (!mounted || _line == null) return;
    _said.value = Said.guess(_line!.text, flac, voice.length.inMilliseconds / 1000);
    await player.open(flac, play: true);
  }

  void _next() {
    unawaited(player.stop());
    renew();
    setState(() => _at++);
    if (_line == null && _lines!.isNotEmpty) _load();
  }

  Future<void> _send() async {
    final line = _line;
    if (line == null || _busy) return;
    setState(() => _busy = true);
    await voice.stop();
    final s = await teacher.sendRead(voice, line);
    if (!mounted) return;
    _mine.insert(0, s);
    _busy = false;
    _sent++;
    if (_sent == 10 || _sent % 50 == 0) party(context);
    _next();
  }

  Future<void> _paste() async {
    var lang = _lang.isEmpty ? 'ps' : _lang;
    final text = await write(
      context,
      icon: Icons.content_paste_rounded,
      tone: Tone.amber,
      title: 'خپل متن راوړئ',
      text: 'شعر، خبر، کیسه یا هر متن. زه یې په جملو وېشم.',
      hint: 'متن دلته پېسټ کړئ…',
      yes: 'جملې جوړې کړئ',
      lines: 6,
      wrong: (v) => sentences(v).isEmpty ? 'لږ تر لږه یوه جمله ولیکئ.' : null,
    );
    if (text == null || !mounted) return;
    // English is seen by its letters; Pashto by letters only it has.
    if (RegExp('[a-zA-Z]').allMatches(text).length > text.length / 2) lang = 'en';
    if (RegExp('[ټډړښږځڅڼۍې]').hasMatch(text)) lang = 'ps';
    setState(() {
      _lines = [for (final s in sentences(text)) Line({'text': s, 'lang': lang})];
      _of = _lines!.length;
      _at = 0;
      _trouble = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), line = _line;
    return Stage(
      'جملې ولولئ',
      under: _sent == 0 ? null : 'نن مو ${digits(_sent)} ولوستلې',
      tone: Tone.amber,
      wide: 640,
      actions: [Dot(Icons.content_paste_rounded, tip: 'خپل متن راوړئ', key: const Key('own-text'), onTap: _paste)],
      foot: line == null
          ? null
          : ListenableBuilder(
              listenable: voice,
              builder: (context, _) {
                final ready = voice.length.inMilliseconds >= 700;
                return Row(children: [
                  Expanded(flex: 2, child: Cta('بله جمله', icon: Icons.skip_next_rounded, kind: Kind.plain, onTap: _busy ? null : _next)),
                  const SizedBox(width: 10),
                  Expanded(flex: 3, child: Cta('سم مې ولوست', key: const Key('read-send'), icon: Icons.check_rounded, busy: _busy, tone: Tone.leaf, onTap: ready ? _send : null)),
                ]);
              },
            ),
      body: _lines == null
          ? Alone(_trouble == null ? const Waiting(rows: 2) : Notice(_trouble, again: _load))
          : line == null
              ? Alone(
                  Nothing(Icons.menu_book_rounded, Tone.amber, _sent > 0 ? 'ټولې جملې مو ولوستلې' : 'اوس جملې نشته',
                      text: 'خپل متن راوړئ: شعر، خبر یا کیسه. زه یې په جملو وېشم او تاسو یې لولئ.',
                      action: Cta('خپل متن راوړئ', icon: Icons.content_paste_rounded, tone: Tone.amber, onTap: _paste)),
                )
              : Pages([
                  Row(children: [
                    Expanded(child: Meter(_of == 0 ? 0 : (_at + 1) / math.max(_of, _lines!.length), tall: 7, tone: Tone.amber)),
                    const SizedBox(width: 12),
                    Text('${digits(_at + 1)} له ${digits(math.max(_of, _lines!.length))}', style: l.small),
                  ]),
                  const SizedBox(height: 14),
                  Swap(
                    Leaf(
                      key: ValueKey('${line.id}${line.text}'),
                      round: 32,
                      pad: const EdgeInsets.fromLTRB(22, 26, 22, 26),
                      child: Lit(
                        sound: player,
                        said: _said,
                        seconds: voice.length.inMilliseconds / 1000,
                        text: line.text,
                        builder: (context, now) => Text.rich(
                          TextSpan(children: [
                            if (now == null) TextSpan(text: line.text) else ...[
                              TextSpan(text: now.textBefore(line.text)),
                              TextSpan(text: now.textInside(line.text), style: TextStyle(color: l.onKey)),
                              TextSpan(text: now.textAfter(line.text)),
                            ],
                          ]),
                          key: const Key('line'), textAlign: TextAlign.center, textDirection: way(line.lang), style: l.script.copyWith(fontSize: 26, height: 1.9, fontWeight: FontWeight.w500)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListenableBuilder(
                    listenable: voice,
                    builder: (context, _) => Column(children: [
                      _Ear(voice, key: const Key('read'), tone: Tone.amber, size: 190, onTap: _busy ? null : _tap),
                      Text(
                        switch (voice.state) {
                          VoiceState.off => 'ټک یې کړئ او جمله په لوړ غږ ولولئ',
                          VoiceState.on => 'اورم… چې ویې لولئ، بیا ټک کړئ',
                          VoiceState.failed => voice.error ?? '',
                          _ => 'ښه! ولېږئ یې، یا یې بیا ولولئ',
                        },
                        textAlign: TextAlign.center,
                        style: l.title.copyWith(color: voice.state == VoiceState.failed ? l.no : l.ink),
                      ),
                      if (voice.state == VoiceState.paused || voice.state == VoiceState.done)
                        Padding(padding: const EdgeInsets.only(top: 6), child: TextButton.icon(onPressed: _hearOwn, icon: const Icon(Icons.volume_up_rounded), label: const Text('خپل غږ واورئ'))),
                    ]),
                  ),
                  if (_lang.isNotEmpty || _at == 0 && _sent == 0) ...[
                    const SizedBox(height: 14),
                    Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                      for (final (k, name) in [('', 'ټولې ژبې'), for (final e in languages.entries) (e.key, e.key == 'fa' ? 'دري' : e.value)])
                        Chip2(name, on: _lang == k, tone: Tone.amber, onTap: () {
                          _lang = k;
                          _load();
                        }),
                    ]),
                  ],
                  if (_mine.isNotEmpty) const Part('لېږل شوې جملې'),
                  for (final s in _mine.take(6)) Padding(padding: const EdgeInsets.only(bottom: 10), child: _ReadRow(s)),
                ]),
    );
  }
}

/// A sentence that was read, and what the model heard in it.
class _ReadRow extends StatelessWidget {
  const _ReadRow(this.s);
  final Sending s;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), teacher = Scope.of(context).teacher;
    final heard = s.heard;
    return Leaf(
      round: 22,
      pad: const EdgeInsetsDirectional.fromSTEB(14, 10, 10, 10),
      child: Row(children: [
        if (s.busy)
          SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.6, color: Tone.amber.word(l)))
        else
          Icon(s.state == SendState.done ? Icons.check_circle_rounded : Icons.error_rounded, size: 22, color: s.state == SendState.done ? l.yes : l.no),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.read!.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: l.body),
            if (heard != null && heard.isNotEmpty) Text('سمّاع واورېدل: $heard', maxLines: 2, overflow: TextOverflow.ellipsis, style: l.small) else if (s.error != null) Text(s.error!, style: l.small.copyWith(color: l.no)),
          ]),
        ),
        if (s.state == SendState.failed) TextButton(onPressed: () => teacher.retry(s), child: const Text('بیا')),
      ]),
    );
  }
}

// ---------------------------------------------------------------- trying the model
/// Speak, or give a file: the model writes, and nothing is kept.
class TryPage extends StatelessWidget {
  const TryPage({super.key});

  @override
  Widget build(BuildContext context) => const Stage('سمّاع وازمویئ', tone: Tone.orchid, wide: 720, body: TryBody());
}

class TryBody extends StatefulWidget {
  const TryBody({super.key});

  @override
  State<TryBody> createState() => _TryBodyState();
}

class _TryBodyState extends State<TryBody> with _Records {
  final _text = GlobalKey();
  List<Heard>? _words;
  XFile? _file;
  bool _mic = false;
  bool _busy = false;
  double? _part;
  String? _trouble;
  String _lang = '';

  Future<void> _tap() async {
    unawaited(HapticFeedback.mediumImpact());
    if (voice.state == VoiceState.on) {
      await voice.stop();
      final f = XFile.fromData(await voice.pack(), name: 'voice.flac', mimeType: 'audio/flac');
      _mic = true;
      await _ask(f, () async => player.open(await f.readAsBytes(), play: false));
      return;
    }
    unawaited(player.stop());
    if (voice.state != VoiceState.off) renew();
    setState(() => _words = null);
    await voice.start();
  }

  Future<void> _pick() async {
    final f = (await pickSounds(context, one: true)).firstOrNull;
    if (f == null || !mounted) return;
    _mic = false;
    await _ask(f, () async => kIsWeb ? player.open(await f.readAsBytes(), play: false) : player.openFile(f.path));
  }

  Future<void> _ask(XFile f, Future<void> Function() open) async {
    setState(() {
      _busy = true;
      _part = null;
      _trouble = null;
      _words = null;
      _file = f;
    });
    try {
      final got = await teacher.tryOut(f, langs: [if (_lang.isNotEmpty) _lang], say: (s) {
        if (mounted) setState(() => _part = (s?.done ?? 0) == 0 ? null : s!.done);
      });
      await open().catchError((_) {}); // the text is there without the sound
      if (mounted) setState(() => _words = got);
    } on ClassError catch (e) {
      if (mounted) setState(() => _trouble = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _teach() {
    final f = _file!;
    teacher.send(f, _mic ? 'ازمویل شوی غږ' : f.name, mic: false, langs: [if (_lang.isNotEmpty) _lang]);
    toast(context, 'دا غږ سمولو ته لېږل کېږي. چې چمتو شو، تېروتنې یې سمې کړئ.', icon: Icons.school_rounded);
    if (Navigator.canPop(context)) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    if (!teacher.can('try')) return const Alone(Unknown());
    final words = _words;
    return ListenableBuilder(
      listenable: Listenable.merge([voice, player, player.where]),
      builder: (context, _) {
        final on = voice.state == VoiceState.on;
        return Pages([
          Text('خبرې وکړئ یا فایل راوړئ. سمّاع یې لیکي، او هېڅ شی نه ساتل کېږي.', textAlign: TextAlign.center, style: l.body.copyWith(color: l.dim)),
          Center(child: _Ear(voice, key: const Key('try'), tone: Tone.orchid, size: words == null ? 220 : 160, onTap: _busy ? null : _tap)),
          Text(
            _busy ? (_part == null ? 'سمّاع اوري…' : 'سمّاع اوري… ${digits((_part! * 100).round())}٪') : (on ? '${clock(voice.length)}  ·  بس که شو، بیا ټک کړئ' : (voice.error ?? 'ټک یې کړئ او خبرې وکړئ')),
            textAlign: TextAlign.center,
            style: l.title,
          ),
          if (_busy) Padding(padding: const EdgeInsets.fromLTRB(60, 14, 60, 0), child: Meter(_part, tall: 7, tone: Tone.orchid)),
          const SizedBox(height: 18),
          if (!on && !_busy)
            Row(children: [
              Expanded(child: Cta('فایل راوړئ', key: const Key('try-file'), icon: Icons.audio_file_rounded, kind: Kind.soft, tone: Tone.orchid, tall: 50, onTap: _pick)),
              const SizedBox(width: 10),
              PopupMenuButton<String>(
                tooltip: 'ژبه',
                onSelected: (v) => setState(() => _lang = v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: '', child: Text('ژبه پخپله')),
                  for (final e in languages.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
                ],
                child: Padding(padding: const EdgeInsets.all(8), child: Tag(_lang.isEmpty ? 'ژبه پخپله' : languages[_lang]!, icon: Icons.translate_rounded, tone: Tone.orchid)),
              ),
            ]),
          Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_trouble)),
          if (words != null) ...[
            const SizedBox(height: 6),
            Rise(
              0,
              child: Leaf(
                key: _text,
                round: 32,
                pad: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (words.isEmpty)
                    Text('په دې غږ کې مې خبرې وا نه ورېدې.', textAlign: TextAlign.center, style: l.body)
                  else
                    Wrap(textDirection: RegExp('[a-zA-Z]').hasMatch(words.first.word) ? TextDirection.ltr : TextDirection.rtl, spacing: 3, runSpacing: 4, children: [
                      for (final (i, w) in words.indexed) _word(l, w, i),
                    ]),
                  if (words.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 10),
                    Text('پر هرې کلمې ټک کړئ، غږ یې اورئ. رنګه کلمې هغه دي چې سمّاع پکې شک لري.', style: l.small),
                  ],
                ]),
              ),
            ),
            if (words.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(children: [
                Dot(player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tip: 'واورئ', size: 54, onTap: () {
                  player.only = null;
                  player.toggle();
                }),
                const SizedBox(width: 10),
                Dot(Icons.copy_rounded, tip: 'متن کاپي کړئ', size: 54, onTap: () async {
                  await Clipboard.setData(ClipboardData(text: words.map((w) => w.word).join(' ')));
                  if (context.mounted) toast(context, 'متن کاپي شو.', icon: Icons.copy_rounded);
                }),
                const SizedBox(width: 10),
                Expanded(child: Cta('تېروتنې یې ور زده کړئ', key: const Key('teach'), icon: Icons.school_rounded, tone: Tone.violet, onTap: _teach)),
              ]),
            ],
          ],
        ]);
      },
    );
  }

  Widget _word(Look l, Heard w, int i) {
    final all = player.length.inMilliseconds / 1000;
    final now = all > 0 && player.playing && player.at * all >= w.from && player.at * all < w.to;
    final (Color ground, Color ink) = now
        ? (l.key, l.onKey)
        : w.sure < 0.5
            ? (Tone.rose.veil(l), Tone.rose.word(l))
            : w.sure < 0.8
                ? (Tone.amber.veil(l), l.ink)
                : (Colors.transparent, l.ink);
    return Tooltip(
      message: '${digits((w.sure * 100).round())}٪ ډاډه',
      child: GestureDetector(
        onTap: all == 0
            ? null
            : () {
                player.only = (math.max(0, (w.from - 0.05) / all), math.min(1, (w.to + 0.1) / all));
                player.seek(player.only!.$1);
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: ShapeDecoration(color: ground, shape: Look.round(11)),
          child: Text(w.word, style: l.script.copyWith(color: ink, height: 1.75)),
        ),
      ),
    );
  }
}
