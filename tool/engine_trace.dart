// Feeds a raw 16 kHz mono s16 recording through AudioAnalyzer and
// GeminiLiveEngine at real-time pace and prints every engine event:
//
//   GEMINI_API_KEY=... dart run tool/engine_trace.dart FILE [seconds]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> args) async {
  final key = Platform.environment['GEMINI_API_KEY'] ?? '';
  final bytes = File(args[0]).readAsBytesSync();
  final limit = args.length > 1 ? int.parse(args[1]) : 1 << 30;
  final pcm = Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
  // VOCAB: a JSON list of words; "AFG" in it stands for the app's Afghan list.
  final vocabJson = Platform.environment['VOCAB'];
  final vocab = <String>[
    for (final w in (vocabJson == null ? const <Object?>[] : jsonDecode(vocabJson) as List))
      if (w == 'AFG') ...afghanVocabulary else '$w',
  ];
  final engine = GeminiLiveEngine(GeminiLiveConfig(apiKey: key, vocabulary: vocab));
  final t0 = DateTime.now();
  String t() => (DateTime.now().difference(t0).inMilliseconds / 1000).toStringAsFixed(1).padLeft(5);
  var interims = 0;
  engine.events.listen((e) {
    switch (e) {
      case FinalText(:final text, :final latency):
        stdout.writeln('${t()} FINAL (${latency?.inMilliseconds} ms) $text');
      case InterimText():
        interims++;
      case EngineStatus(:final state, :final message):
        stdout.writeln('${t()} status ${state.name} ${message ?? ''}');
      case EngineDebug(:final text):
        if (!text.startsWith('←') && !text.startsWith('→ setup')) stdout.writeln('${t()} debug $text');
      default:
        stdout.writeln('${t()} $e');
    }
  });
  await engine.start();
  final analyzer = AudioAnalyzer();
  final start = DateTime.now();
  var lastTurns = 0;
  for (var i = 0, n = 0; i + kBlockSamples <= pcm.length && n < limit * 10; i += kBlockSamples, n++) {
    final wait = start.add(kBlockDuration * n).difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    final block = Int16List.fromList(pcm.sublist(i, i + kBlockSamples));
    final info = analyzer.analyze(block);
    engine.add(AudioBlock(pcm: block, startSample: i, info: info)..releasedAt = DateTime.now());
    if (engine.turns != lastTurns) {
      lastTurns = engine.turns;
      stdout.writeln('${t()} cut #${engine.turns} (scene ${info.scene.name}, interims so far $interims)');
    }
  }
  for (var k = 0; k < 30; k++) {
    await Future<void>.delayed(kBlockDuration);
    final z = Int16List(kBlockSamples);
    engine.add(AudioBlock(pcm: z, startSample: 0, info: analyzer.analyze(z))..releasedAt = DateTime.now());
  }
  stdout.writeln('${t()} done: turns ${engine.turns}, sent ${engine.sentBlocks} blocks, interims $interims');
  await engine.stop();
  exit(0);
}
