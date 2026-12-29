import 'dart:async';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import '../core/voice.dart';
import 'clips.dart';
import 'kit.dart';
import 'look.dart';
import 'scope.dart';
import 'words.dart';

/// One's own work: bring sound, correct its text, see what became of it.
class WorkBody extends StatefulWidget {
  const WorkBody({super.key, this.above});

  /// The board of somebody who only works here.
  final Widget? above;

  @override
  State<WorkBody> createState() => _WorkBodyState();
}

class _WorkBodyState extends State<WorkBody> {
  late final Teacher _teacher = Scope.of(context).teacher;
  bool _asking = false;

  Future<void> _open(Widget page) async {
    await openPage<void>(context, page);
    unawaited(_teacher.refresh());
  }

  Future<void> _file() async {
    final phone = defaultTargetPlatform == TargetPlatform.android && !kIsWeb;
    final types = phone
        ? const XTypeGroup(label: 'غږونه', mimeTypes: ['audio/*'])
        : const XTypeGroup(
            label: 'غږونه او ویډیوګانې',
            extensions: ['mp3', 'm4a', 'aac', 'ogg', 'opus', 'oga', 'wav', 'flac', 'wma', 'amr', '3gp', 'mp4', 'mkv', 'webm', 'mov', 'avi'],
          );
    try {
      for (final f in await openFiles(acceptedTypeGroups: [types])) {
        _teacher.send(f, f.name.isEmpty ? 'فایل' : f.name);
      }
    } catch (e) {
      debugPrint('files: $e');
      if (mounted) toast(context, 'فایل پرانیستل نه شو. بل یې وازمویئ.');
    }
  }

  Future<void> _radio() async {
    setState(() => _asking = true);
    final ok = await attempt(context, () => _teacher.room.moreRadio(10));
    if (!mounted) return;
    setState(() => _asking = false);
    if (ok) await _open(const CorrectPage());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) => Loaded<Me>(
          above: widget.above,
          value: _teacher.me,
          trouble: _teacher.trouble,
          load: _teacher.refresh,
          builder: (context, me) => [
            if (widget.above == null && me.open.clips > 0) ...[
              KeyButton('${digits(me.open.clips)} ټوټې سمې کړئ', key: const Key('correct'), icon: Icons.edit_note_rounded, tall: 56, onPressed: () => _open(const CorrectPage())),
              const SizedBox(height: 14),
            ],
            Entry(Icons.mic_rounded, 'غږ ثبت کړئ', 'خپلې خبرې، په خپله لهجه', key: const Key('record-open'), onTap: () => _open(const RecordPage())),
            const SizedBox(height: 10),
            Entry(Icons.folder_open_rounded, 'فایل راوړئ', 'مرکه، بیان یا خبر، تر ۹۰ دقیقو', onTap: _file),
            if (me.radio) ...[
              const SizedBox(height: 10),
              Entry(Icons.radio_rounded, 'د راډیو غږونه', 'لس چمتو ټوټې، چې سمّاع پکې شک لري', key: const Key('radio'), busy: _asking, onTap: _radio),
            ],
            for (final s in _teacher.sending) ...[const SizedBox(height: 10), _OnItsWay(s, _teacher)],
            Heading('زما کار', trailing: me.today > 0 ? Stamp('نن ${howLong(me.today)}', color: Look.of(context).yes) : null),
            Tally(waiting: me.waiting, yes: me.yes, no: me.no, onTap: (state, title) => _open(ClipsPage(title, state))),
            if (me.waiting.clips + me.yes.clips == 0) const _How(),
          ],
        ),
      );
}

/// The three steps, for whoever is here the first time.
class _How extends StatelessWidget {
  const _How();

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Heading('څنګه کار کوي؟'),
      for (final (n, text) in const [
        ('۱', 'غږ ثبت کړئ یا یې راوړئ. سمّاع لومړی پخپله لیکي.'),
        ('۲', 'تاسو غږ اورئ او تېروتنې یې سموئ.'),
        ('۳', 'مدیر یې ګوري او مني، بیا یې سمّاع زده کوي.'),
      ])
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 26, child: Text(n, style: Look.title(17, color: c.wait))),
            Expanded(child: Text(text, style: Look.text(16.5, color: c.ink))),
          ]),
        ),
    ]);
  }
}

class _OnItsWay extends StatelessWidget {
  const _OnItsWay(this.s, this.teacher);
  final Sending s;
  final Teacher teacher;

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final part = digits((s.part * 100).round());
    final text = switch (s.state) {
      SendState.sending => 'لېږل کېږي… $part٪',
      SendState.hearing => s.part == 0 ? 'سمّاع ته ورسېد، په نوبت کې دی…' : 'سمّاع یې اوري او لیکي… $part٪',
      SendState.done => '${digits(s.clips)} ټوټې چمتو شوې؛ اوس یې متن سم کړئ',
      SendState.failed => s.error ?? 'ونه شو',
    };
    return Leaf(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(children: [
        Icon(
          switch (s.state) {
            SendState.done => Icons.check_circle_rounded,
            SendState.failed => Icons.error_rounded,
            _ => s.mic ? Icons.mic_rounded : Icons.audio_file_rounded,
          },
          color: switch (s.state) { SendState.done => c.yes, SendState.failed => c.no, _ => c.dim },
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Look.title(14.5, color: c.ink)),
            Text(text, style: Look.text(15.5, color: c.dim, height: 1.5)),
            if (s.busy) ...[const SizedBox(height: 6), Measure(s.state == SendState.hearing && s.part == 0 ? null : s.part, tall: 6)],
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
            icon: const Icon(Icons.close_rounded),
          ),
      ]),
    );
  }
}

/// What somebody could talk about, who does not know what to say.
const _topics = [
  'نن مو له سهاره تر اوسه څه وکړل؟',
  'د خپل کلي یا ښار په اړه وغږېږئ.',
  'یوه پخوانۍ کیسه یا متل ووایئ.',
  'خپله مشغولا او دنده بیان کړئ.',
  'یو خواږه څنګه پخېږي؟ ګام په ګام یې ووایئ.',
  'د ماشومتوب یوه خاطره ووایئ.',
  'د نن خبرونه په خپلو خبرو کې ووایئ.',
  'د خپلې سیمې د هوا او کروندو په اړه وغږېږئ.',
];

/// The microphone: the whole board is one button, with the time and the
/// voice as it is heard.
class RecordPage extends StatefulWidget {
  const RecordPage({super.key});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  late final Teacher _teacher = Scope.of(context).teacher;
  late VoiceRecording _v = VoiceRecording(_teacher.microphone())..addListener(_hear);
  int _topic = math.Random().nextInt(_topics.length);
  bool _packing = false;

  /// The last moments of the voice.
  final _levels = <double>[];

  void _hear() {
    if (_v.state == VoiceState.on) _levels.add(_v.level);
    if (_levels.length > 60) _levels.removeAt(0);
  }

  @override
  void dispose() {
    _v.dispose();
    super.dispose();
  }

  Future<void> _again() async {
    if (_v.length.inSeconds > 5 && !await sure(context, 'دا ثبت پرېږدئ؟', 'غږ به پاک شي او له سره به یې ثبتوئ.', 'پاک یې کړئ')) return;
    if (!mounted) return;
    setState(() {
      _v.dispose();
      _levels.clear();
      _v = VoiceRecording(_teacher.microphone())..addListener(_hear);
    });
  }

  Future<void> _tap() async {
    switch (_v.state) {
      case VoiceState.off:
        await _v.start();
      case VoiceState.failed:
        await _again();
        await _v.start();
      case VoiceState.on:
        await _v.pause();
      case VoiceState.paused:
        await _v.resume();
      case VoiceState.done:
    }
  }

  Future<void> _send() async {
    setState(() => _packing = true);
    await _v.stop();
    await _teacher.sendVoice(_v);
    if (!mounted) return;
    toast(context, 'غږ لېږل کېږي. چې چمتو شو، متن یې سم کړئ.');
    Navigator.of(context).pop();
  }

  Future<void> _back(bool popped, Object? _) async {
    if (popped || _packing) return;
    if (await sure(context, 'له ثبت څخه ووځئ؟', 'ثبت شوی غږ به پاک شي.', 'وځم') && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _v,
        builder: (context, _) {
          final c = Look.of(context);
          final on = _v.state == VoiceState.on, some = _v.length.inMilliseconds > 0;
          final deaf = on && _v.length.inSeconds >= 4 && _v.peak < 0.25;
          final bad = deaf || _v.state == VoiceState.failed;
          String two(int n) => digits('$n'.padLeft(2, '0'));
          return PopScope(
            canPop: !some || _packing,
            onPopInvokedWithResult: _back,
            child: Sheet(
              'غږ ثبت کړئ',
              wide: 620,
              foot: !some
                  ? null
                  : Row(children: [
                      Expanded(flex: 2, child: KeyButton('له سره', icon: Icons.replay_rounded, kind: KeyKind.plain, onPressed: _packing ? null : _again)),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: KeyButton('بس، ولېږئ', key: const Key('record-send'), icon: Icons.send_rounded, busy: _packing, onPressed: _v.length.inSeconds < 3 ? null : _send),
                      ),
                    ]),
              body: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 20), children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('څه ووایئ؟ د بېلګې په توګه:', style: Look.text(15.5, color: c.dim)),
                      Text(_topics[_topic], style: Look.title(18, color: c.ink)),
                    ]),
                  ),
                  TextButton.icon(onPressed: () => setState(() => _topic = (_topic + 1) % _topics.length), icon: const Icon(Icons.refresh_rounded), label: const Text('بله')),
                ]),
                const SizedBox(height: 16),
                Semantics(
                  button: true,
                  label: on ? 'ودروئ' : 'ثبت پیل کړئ',
                  excludeSemantics: true,
                  child: Material(
                    color: Look.board,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const Key('record'),
                      onTap: _packing || _v.state == VoiceState.done ? null : _tap,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 26, 18, 24),
                        child: Column(children: [
                          Text('${two(_v.length.inMinutes)}:${two(_v.length.inSeconds % 60)}',
                              textDirection: TextDirection.ltr, style: Look.title(46, color: Look.chalk, weight: FontWeight.w800, height: 1.3)),
                          const SizedBox(height: 6),
                          SizedBox(height: 64, width: double.infinity, child: CustomPaint(painter: _VoicePainter(List.of(_levels), on))),
                          const SizedBox(height: 18),
                          Container(
                            width: 92,
                            height: 92,
                            decoration: BoxDecoration(color: on ? Look.chalk : const Color(0xFFD9432F), shape: BoxShape.circle),
                            child: Icon(on ? Icons.pause_rounded : Icons.mic_rounded, size: 50, color: on ? Look.board : Colors.white),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            switch (_v.state) {
                              VoiceState.off => 'دلته ټک ووهئ او خبرې پیل کړئ',
                              VoiceState.on => deaf ? 'غږ مو نه اورېدل کېږي. مایکروفون ته نږدې شئ.' : 'اورم… د درېدو لپاره بیا ټک ووهئ',
                              VoiceState.paused => 'درېدلی دی. دوام ورکړئ، یا یې ولېږئ.',
                              VoiceState.done => '۲۰ دقیقې پوره شوې. اوس یې ولېږئ.',
                              VoiceState.failed => _v.error ?? '',
                            },
                            textAlign: TextAlign.center,
                            style: Look.title(15.5, color: bad ? Look.marigold : Look.chalk),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text('غږ مو یوازې د سمّاع د زده کړې لپاره ساتل کېږي، او مدیر یې اورېدلای شي.', textAlign: TextAlign.center, style: Look.text(15, color: c.dim)),
              ]),
            ),
          );
        },
      );
}

/// The voice in chalk, the newest moment at the right edge.
class _VoicePainter extends CustomPainter {
  const _VoicePainter(this.levels, this.on);
  final List<double> levels;
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 60;
    final step = size.width / n, mid = size.height / 2;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = step * 0.5;
    for (var i = 0; i < n; i++) {
      final k = levels.length - n + i, x = (i + 0.5) * step;
      final h = k < 0 ? 1.5 : math.max(1.5, levels[k] * (mid - 3));
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), p..color = k < 0 ? Look.boardLine : (on ? Look.marigold : Look.chalkDim));
    }
  }

  @override
  bool shouldRepaint(_VoicePainter old) => true;
}
