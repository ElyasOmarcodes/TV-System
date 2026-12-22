// Runs the caption pipeline on live channels from the command line, several
// at once, the way the app's monitor does:
//
//   dart run tool/caption_probe.dart [--seconds 60] [--key KEY] id [id ...]
//
// Without a key it shows what the audio stage does (scene per second and
// the clips it would send). With a Gemini key (or GEMINI_API_KEY) it runs
// the real engines and prints the captions with their delay.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tv_system/captions/dsp/segmenter.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> args) async {
  var seconds = 60;
  var key = Platform.environment['GEMINI_API_KEY'] ?? '';
  final ids = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--seconds') {
      seconds = int.parse(args[++i]);
    } else if (args[i] == '--key') {
      key = args[++i];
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
    final c = channels[id];
    if (c == null) {
      stderr.writeln('unknown channel $id');
      exit(2);
    }
    final target = CaptionTarget(
      id: id,
      name: c['name'] as String,
      urls: [for (final s in (c['sources'] as List).cast<Map<String, dynamic>>()) s['url'] as String],
      langs: (c['langs'] as List).cast<String>(),
      isRadio: c['kind'] == 'radio',
    );
    final settings = EngineSettings(apiKey: key);
    final s = CaptionSession(
      target: target,
      engine: () => key.isEmpty ? _DryEngine(id) : buildEngine(target, settings),
    );
    final mode = key.isEmpty ? 'audio only' : engineFor(target, settings).name;
    stdout.writeln('▶ $id (${target.langs.join('+')}, $mode) ${target.urls.first}');
    var lines = 0;
    DateTime? firstAudio;
    s.addListener(() {
      if (firstAudio == null && s.state == SessionState.listening) {
        firstAudio = DateTime.now();
        stdout.writeln('  [$id] audio after ${firstAudio!.difference(started).inMilliseconds} ms');
      }
      while (lines < s.captions.lines.length) {
        final l = s.captions.lines[lines++];
        final lag = l.latency == null ? '' : ' (+${(l.latency!.inMilliseconds / 1000).toStringAsFixed(1)} s)';
        stdout.writeln('  [$id] ${l.text}$lag');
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
        '  latency ${s.captions.latency?.inMilliseconds ?? '-'} ms · lines ${s.captions.lines.length}');
    for (final d in s.debug.where((d) => d.contains('capture') || d.contains('HTTP'))) {
      stdout.writeln('  · $d');
    }
  }
  stdout.writeln('memory ${(ProcessInfo.currentRss / 1e6).toStringAsFixed(0)} MB '
      '(start ${(rss0 / 1e6).toStringAsFixed(0)} MB)');
  for (final s in sessions) {
    await s.stop();
  }
  await Future<void>.delayed(const Duration(seconds: 1));
  exit(0);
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
