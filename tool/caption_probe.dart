// Runs the caption pipeline on live channels from the command line, several
// at once, the way the app's monitor does:
//
//   dart run tool/caption_probe.dart [--seconds 60] [--key KEY]
//       [--mode auto|live|clips] [--server ADDRESS] id [id ...]
//
// --server captions with our own model (asr/space) instead of Gemini; the
// token of a private Space comes from HF_TOKEN.
//
// An id may also be file:PATH[:LANGS] for a raw 16 kHz mono s16 recording,
// played at real-time pace, e.g. file:rta.raw:ps. --verbose prints every
// engine message.
//
// When a channel's decoder is closed (a dead source, a retry), ffmpeg may
// write its own log lines ("[hls @ …] Opening …") to stderr: run with
// 2>/dev/null to hide them.
//
// Without a key it shows what the audio stage does (scene per second and
// the clips it would send). With a Gemini key (or GEMINI_API_KEY) it runs
// the real engines and prints the captions with their delay.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tv_system/captions/capture/capture_api.dart';
import 'package:tv_system/captions/dsp/segmenter.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/refiner.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> argv) async {
  final args = [...argv];
  var seconds = 60;
  var key = Platform.environment['GEMINI_API_KEY'] ?? '';
  var mode = EngineMode.auto;
  var server = '';
  final verbose = args.remove('--verbose');
  final ids = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--seconds') {
      seconds = int.parse(args[++i]);
    } else if (args[i] == '--key') {
      key = args[++i];
    } else if (args[i] == '--server') {
      server = args[++i];
    } else if (args[i] == '--mode') {
      mode = EngineMode.values.byName(args[++i]);
    } else {
      ids.add(args[i]);
    }
  }
  if (ids.isEmpty) {
    stderr.writeln('usage: dart run tool/caption_probe.dart [--seconds N] [--key KEY] channel-id ...');
    exit(2);
  }
  final catalog = jsonDecode(File('assets/catalog.json').readAsStringSync()) as Map<String, dynamic>;
  final channels = {
    for (final c in (catalog['channels'] as List).cast<Map<String, dynamic>>()) c['id'] as String: c,
  };

  final sessions = <CaptionSession>[];
  final started = DateTime.now();
  for (final id in ids) {
    final isFile = id.startsWith('file:');
    final c = isFile ? null : channels[id];
    if (c == null && !isFile) {
      stderr.writeln('unknown channel $id');
      exit(2);
    }
    final fileParts = isFile ? id.substring(5).split(':') : const <String>[];
    final target = isFile
        ? CaptionTarget(
            id: id,
            name: fileParts.first.split('/').last,
            urls: [fileParts.first],
            langs: fileParts.length > 1 ? fileParts[1].split('+') : const ['ps'],
            isRadio: true,
          )
        : CaptionTarget(
            id: id,
            name: c!['name'] as String,
            urls: [for (final s in (c['sources'] as List).cast<Map<String, dynamic>>()) s['url'] as String],
            langs: (c['langs'] as List).cast<String>(),
            isRadio: c['kind'] == 'radio',
          );
    final settings = EngineSettings(
      apiKey: key,
      mode: mode,
      writer: server.isEmpty ? CaptionWriter.gemini : CaptionWriter.sammaa,
      server: server,
      serverToken: Platform.environment['HF_TOKEN'] ?? '',
    );
    final s = CaptionSession(
      target: target,
      capture: isFile ? _fileCapture : null,
      engine: () => settings.ready ? buildEngine(target, settings) : _DryEngine(id),
      refiner: (onResult) {
        final dump = Platform.environment['DUMP_DIR'];
        final real = buildRefiner(target, settings, onResult, heard: true);
        if (dump == null || real == null) return real;
        return _DumpRefiner(real, dump, onResult, sendToo: Platform.environment['DUMP_ONLY'] != '1');
      },
      audible: Platform.environment['AUDIBLE'] == '1',
    );
    final kind = !settings.ready ? 'audio only' : server.isNotEmpty ? 'our model' : engineFor(target, settings).name;
    stdout.writeln('▶ $id (${target.langs.join('+')}, $kind) ${target.urls.first}');
    final shown = <int>{};
    final settled = <int>{};
    DateTime? firstAudio;
    s.addListener(() {
      if (firstAudio == null && s.state == SessionState.listening) {
        firstAudio = DateTime.now();
        stdout.writeln('  [$id] audio after ${firstAudio!.difference(started).inMilliseconds} ms');
      }
      for (final l in s.captions.lines) {
        final lag = l.latency == null ? '' : ' (+${(l.latency!.inMilliseconds / 1000).toStringAsFixed(1)} s)';
        final t = DateTime.now().difference(started).inMilliseconds / 1000;
        if (shown.add(l.id)) stdout.writeln('  [$id ${t.toStringAsFixed(1)}] #${l.id} ${l.state.name}: ${l.text}$lag');
        if ((l.state == TextState.verified || l.state == TextState.kept) && settled.add(l.id) && l.state != TextState.live) {
          if (l.state == TextState.verified) {
            stdout.writeln('  [$id ${t.toStringAsFixed(1)}] #${l.id} ✓ ${l.model}: ${l.text}'
                '${l.liveText == null ? '  (same)' : '\n        live was: ${l.liveText}'}');
          } else {
            stdout.writeln('  [$id ${t.toStringAsFixed(1)}] #${l.id} = kept');
          }
        }
      }
    });
    sessions.add(s);
    await s.start();
  }

  final scenes = {for (final s in sessions) s.target.id: StringBuffer()};
  final timer = Timer.periodic(const Duration(seconds: 1), (_) {
    for (final s in sessions) {
      scenes[s.target.id]!.write(switch (s.scene) {
        AudioScene.speech => 'S',
        AudioScene.music => 'M',
        AudioScene.phone => 'P',
      AudioScene.bed => 'B',
        AudioScene.silence => '.',
        AudioScene.unknown => '?',
      });
    }
  });
  final rss0 = ProcessInfo.currentRss;
  await Future<void>.delayed(Duration(seconds: seconds));
  timer.cancel();
  for (final s in sessions) {
    s.captions.flush();
    stdout.writeln('■ ${s.target.id}: ${s.state.name} ${s.message ?? ''}\n'
        '  scenes ${scenes[s.target.id]}\n'
        '  latency ${s.captions.latency?.inMilliseconds ?? '-'} ms · lines ${s.captions.lines.length}'
        ' · checked ${s.checked} · waiting ${s.checking}');
    for (final d in s.debug.where((d) => verbose || d.contains('capture') || d.contains('HTTP') || d.contains('closed') || d.contains('goAway') || d.contains('took over'))) {
      stdout.writeln('  · $d');
    }
  }
  stdout.writeln('memory ${(ProcessInfo.currentRss / 1e6).toStringAsFixed(0)} MB '
      '(start ${(rss0 / 1e6).toStringAsFixed(0)} MB)');
  if (key.isNotEmpty) {
    for (final m in routerFor(EngineSettings(apiKey: key)).status(ModelUse.clip).where((m) => m.today > 0 || !m.ready)) {
      stdout.writeln('  model ${m.info.name}: ${m.today} sent, ${m.ok} ok'
          '${m.ready ? '' : ', resting (${m.reason?.name}) until ${m.restingUntil}'}');
    }
  }
  for (final s in sessions) {
    await s.stop();
  }
  await Future<void>.delayed(const Duration(seconds: 1));
  exit(0);
}

/// Saves each line's audio and streaming text (for tool/refine_bench.dart).
class _DumpRefiner extends Refiner {
  _DumpRefiner(this.real, this.dir, RefineResult onResult, {required this.sendToo})
      : super(router: real.router, onResult: onResult) {
    Directory(dir).createSync(recursive: true);
  }

  final Refiner real;
  final String dir;
  final bool sendToo;

  @override
  void add(RefineJob job) {
    final n = job.lineId.toString().padLeft(3, '0');
    File('$dir/line_$n.raw').writeAsBytesSync(job.pcm.buffer.asUint8List(job.pcm.offsetInBytes, job.pcm.lengthInBytes));
    File('$dir/line_$n.txt').writeAsStringSync(job.liveText);
    if (sendToo) {
      real.add(job);
    } else {
      onResult(job.lineId, null, null);
    }
  }

  @override
  set watched(bool v) => real.watched = v;

  @override
  void stop() => real.stop();
}

/// Shows the clips that would be sent, without sending them.
class _DryEngine implements CaptionEngine {
  _DryEngine(this.id);

  final String id;
  final _events = StreamController<EngineEvent>.broadcast();
  final _seg = Segmenter();
  int _clips = 0;
  double _sent = 0;

  @override
  String get label => 'dry run';

  @override
  Duration? get textDelay => null;

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  void add(AudioBlock block) {
    final s = _seg.add(block);
    if (s == null) return;
    final skip = s.musicShare > 0.5 && s.speechScore < 0.25;
    _clips++;
    if (!skip) _sent += s.duration.inMilliseconds / 1000;
    _events.add(FinalText(
      '${skip ? '✗ music' : '✓ clip'} ${(s.duration.inMilliseconds / 1000).toStringAsFixed(1)} s '
      '(score ${s.speechScore.toStringAsFixed(2)}${s.phone ? ', phone' : ''}) '
      '#$_clips, ${_sent.toStringAsFixed(0)} s to send',
    ));
  }

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async => _events.close();
}

/// Plays a raw 16 kHz mono s16 file as if it were a live stream.
Stream<CaptureEvent> _fileCapture(String path, {String? userAgent}) async* {
  final bytes = File(path).readAsBytesSync();
  final pcm = Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
  yield const CaptureStatus(CaptureState.running);
  final start = DateTime.now();
  for (var i = 0, n = 0; i + kBlockSamples <= pcm.length; i += kBlockSamples, n++) {
    final due = start.add(kBlockDuration * n);
    final wait = due.difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    yield CapturePcm(Int16List.fromList(pcm.sublist(i, i + kBlockSamples)));
  }
  // Keep the "stream" open (silence) so the engine can finish.
  while (true) {
    await Future<void>.delayed(kBlockDuration);
    yield CapturePcm(Int16List(kBlockSamples));
  }
}
