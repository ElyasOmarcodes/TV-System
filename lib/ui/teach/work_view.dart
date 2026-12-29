import 'dart:async';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../../teach/class_room.dart';
import '../../teach/teacher.dart';
import '../../teach/voice.dart';
import '../glass.dart';
import '../theme.dart';
import '../widgets.dart';
import 'parts.dart';
import 'pieces.dart';

/// One's own work: bring sound, correct its text, see what became of it.
class WorkView extends StatefulWidget {
  const WorkView({super.key});

  @override
  State<WorkView> createState() => _WorkViewState();
}

class _WorkViewState extends State<WorkView> {
  late final Teacher _teacher = AppScope.of(context).teacher;
  bool _asking = false;

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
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
          value: _teacher.me,
          trouble: _teacher.trouble,
          load: _teacher.refresh,
          builder: (context, me) => [
            if (me.open.clips > 0) ...[
              BigButton(
                'متن سم کړئ',
                '${me.open.clips} ټوټې ستاسو لاره ګوري',
                Icons.edit_note_rounded,
                key: const Key('teach-correct'),
                filled: true,
                onTap: () => _open(const CorrectPage()),
              ),
              const SizedBox(height: 10),
            ],
            BigButton('غږ ثبت کړئ', 'خپلې خبرې، په خپله لهجه', Icons.mic_rounded, onTap: () => _open(const RecordPage())),
            const SizedBox(height: 10),
            BigButton('فایل راوړئ', 'ثبت شوې مرکه، بیان یا خبر، تر ۹۰ دقیقو', Icons.folder_open_rounded, onTap: _file),
            if (me.radio) ...[
              const SizedBox(height: 10),
              BigButton('د راډیو غږونه', 'لس چمتو ټوټې، چې موډل پکې شک لري', Icons.radio_rounded, busy: _asking, onTap: _radio),
            ],
            for (final s in _teacher.sending) ...[const SizedBox(height: 10), _SendingRow(s, _teacher)],
            const SizedBox(height: 12),
            Card2(
              title: 'زما کار',
              icon: Icons.bar_chart_rounded,
              trailing: me.today > 0 ? Tag('نن ${howLong(me.today)}', icon: Icons.today_rounded, color: AppColors.ok) : null,
              children: [
                Counts(
                  waiting: me.waiting,
                  yes: me.yes,
                  no: me.no,
                  onTap: (state, title) => _open(PiecesPage(title, state)),
                ),
              ],
            ),
            if (me.waiting.clips + me.yes.clips == 0) ...[const SizedBox(height: 12), const _How()],
          ],
        ),
      );
}

/// The three steps, for whoever is here the first time.
class _How extends StatelessWidget {
  const _How();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card2(title: 'څنګه کار کوي؟', icon: Icons.lightbulb_outline_rounded, children: [
      for (final (icon, text) in const [
        (Icons.mic_rounded, 'غږ ثبت کړئ یا یې راوړئ. سمّاع لومړی پخپله لیکي.'),
        (Icons.edit_rounded, 'تاسو غږ اورئ او تېروتنې یې سموئ.'),
        (Icons.verified_rounded, 'مدیر یې ګوري او مني، بیا یې سمّاع زده کوي.'),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(icon, size: 22, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: t.bodyMedium?.copyWith(height: 1.7))),
          ]),
        ),
    ]);
  }
}

class _SendingRow extends StatelessWidget {
  const _SendingRow(this.s, this.teacher);
  final Sending s;
  final Teacher teacher;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final text = switch (s.state) {
      SendState.sending => 'لېږل کېږي… ${(s.part * 100).round()}٪',
      SendState.hearing => s.part == 0 ? 'سمّاع ته ورسېد، په نوبت کې دی…' : 'سمّاع یې اوري او لیکي… ${(s.part * 100).round()}٪',
      SendState.done => '${s.clips} ټوټې چمتو شوې؛ اوس یې متن سم کړئ',
      SendState.failed => s.error ?? 'ونه شو',
    };
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(children: [
        Icon(
          switch (s.state) {
            SendState.done => Icons.check_circle_rounded,
            SendState.failed => Icons.error_outline_rounded,
            _ => s.mic ? Icons.mic_rounded : Icons.audio_file_rounded,
          },
          color: switch (s.state) { SendState.done => AppColors.ok, SendState.failed => scheme.error, _ => scheme.primary },
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
            Text(text, style: t.bodySmall?.copyWith(height: 1.6)),
            if (s.busy) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: LinearProgressIndicator(value: s.state == SendState.hearing && s.part == 0 ? null : s.part, minHeight: 5),
              ),
            ],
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

/// The microphone: one large button, the time, and what is heard.
class RecordPage extends StatefulWidget {
  const RecordPage({super.key});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  late final AppServices _app = AppScope.of(context);
  late VoiceRecording _v = VoiceRecording(_app.teacher.microphone());
  int _topic = math.Random().nextInt(_topics.length);
  bool _packing = false;

  @override
  void initState() {
    super.initState();
    _app.quiet();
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
      _v = VoiceRecording(_app.teacher.microphone());
    });
  }

  Future<void> _send() async {
    setState(() => _packing = true);
    await _v.stop();
    await _app.teacher.sendVoice(_v);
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
          final t = Theme.of(context).textTheme;
          final scheme = Theme.of(context).colorScheme;
          final on = _v.state == VoiceState.on;
          final some = _v.length.inMilliseconds > 0;
          final deaf = on && _v.length.inSeconds >= 4 && _v.peak < 0.25;
          String two(int n) => '$n'.padLeft(2, '0');
          return PopScope(
            canPop: !some || _packing,
            onPopInvokedWithResult: _back,
            child: Scaffold(
              appBar: AppBar(title: const Text('غږ ثبت کړئ')),
              body: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Panel(
                                padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
                                child: Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('څه ووایئ؟ د بېلګې په توګه:', style: t.labelMedium),
                                      Text(_topics[_topic], style: t.titleMedium?.copyWith(height: 1.7)),
                                    ]),
                                  ),
                                  IconButton(
                                    tooltip: 'بله موضوع',
                                    onPressed: () => setState(() => _topic = (_topic + 1) % _topics.length),
                                    icon: const Icon(Icons.refresh_rounded),
                                  ),
                                ]),
                              ),
                              const SizedBox(height: 26),
                              Text('${two(_v.length.inMinutes)}:${two(_v.length.inSeconds % 60)}',
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(fontFamily: 'Manrope', fontSize: 44, height: 1.2, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 18),
                              Pressable(
                                key: const Key('record'),
                                label: on ? 'ودروئ' : 'ثبت پیل کړئ',
                                onTap: _packing
                                    ? null
                                    : switch (_v.state) {
                                        VoiceState.off || VoiceState.failed => () async {
                                            if (_v.state == VoiceState.failed) await _again();
                                            await _v.start();
                                          },
                                        VoiceState.on => _v.pause,
                                        VoiceState.paused => _v.resume,
                                        VoiceState.done => null,
                                      },
                                // The ring follows the voice.
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 90),
                                  padding: EdgeInsets.all(10 + 26 * _v.level),
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.live.withValues(alpha: on ? 0.18 : 0.08)),
                                  child: Container(
                                    width: 116,
                                    height: 116,
                                    decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.live),
                                    child: Icon(on ? Icons.pause_rounded : Icons.mic_rounded, color: Colors.white, size: 58),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                switch (_v.state) {
                                  VoiceState.off => 'سور ټک ووهئ او خبرې پیل کړئ',
                                  VoiceState.on => deaf ? 'غږ مو نه اورېدل کېږي. مایکروفون ته نږدې شئ.' : 'اورم… د درېدو لپاره بیا ټک ووهئ',
                                  VoiceState.paused => 'درېدلی دی. دوام ورکړئ، یا یې ولېږئ.',
                                  VoiceState.done => '۲۰ دقیقې پوره شوې. اوس یې ولېږئ.',
                                  VoiceState.failed => _v.error ?? '',
                                },
                                textAlign: TextAlign.center,
                                style: t.bodyMedium?.copyWith(height: 1.7, color: deaf || _v.state == VoiceState.failed ? scheme.error : null),
                              ),
                            ]),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Column(children: [
                          if (some)
                            Row(children: [
                              OutlinedButton.icon(
                                onPressed: _packing ? null : _again,
                                icon: const Icon(Icons.replay_rounded),
                                label: const Text('له سره'),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  key: const Key('record-send'),
                                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                                  onPressed: _packing || _v.length.inSeconds < 3 ? null : _send,
                                  icon: _packing
                                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
                                      : const Icon(Icons.send_rounded),
                                  label: const Text('بس، ولېږئ'),
                                ),
                              ),
                            ]),
                          const SizedBox(height: 8),
                          Text('غږ مو یوازې د سمّاع د زده کړې لپاره ساتل کېږي، او مدیر یې اورېدلای شي.', textAlign: TextAlign.center, style: t.labelSmall),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      );
}
