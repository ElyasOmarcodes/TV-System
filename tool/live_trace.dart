// Prints every Gemini Live message for a raw 16 kHz mono s16 recording,
// played at real-time pace, to see how the server segments speech:
//
//   GEMINI_API_KEY=... dart run tool/live_trace.dart FILE [flush-after-s] [pause-ms] [mode]
//
// flush-after-s 0 sends no audioStreamEnd at pauses. mode: VERBATIM or SMART.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/net/live_socket.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> args) async {
  final key = Platform.environment['GEMINI_API_KEY'] ?? '';
  final bytes = File(args[0]).readAsBytesSync();
  final flushAfter = Duration(milliseconds: ((args.length > 1 ? double.parse(args[1]) : 3) * 1000).round());
  final pause = Duration(milliseconds: args.length > 2 ? int.parse(args[2]) : 400);
  final mode = args.length > 3 ? args[3] : 'VERBATIM';
  final pcm = Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
  final env = Platform.environment;
  final config = GeminiLiveConfig(
    apiKey: key,
    model: env['MODEL'] ?? 'gemini-transcribe-live-1',
    languageCodes: [for (final l in (env['LANGS'] ?? '').split(',')) if (l.isNotEmpty) l],
  );
  final setup = config.setup;
  ((setup['setup'] as Map)['inputAudioTranscription'] as Map)['mode'] = mode;
  // RIC='{"automaticActivityDetection":{...}}' tries the server's own pause detection settings.
  final manual = Platform.environment['MANUAL'] == '1';
  final ric = manual ? '{"automaticActivityDetection":{"disabled":true}}' : Platform.environment['RIC'];
  if (ric != null && ric.isNotEmpty) (setup['setup'] as Map)['realtimeInputConfig'] = jsonDecode(ric);

  final t0 = DateTime.now();
  String t() => (DateTime.now().difference(t0).inMilliseconds / 1000).toStringAsFixed(1).padLeft(5);
  final socket = await connectLiveSocket(config.uri);
  final ready = Completer<void>();
  var interims = 0;
  var holding = false;
  final held = <Int16List>[];
  void send(Int16List block) => socket.send(jsonEncode({
        'realtimeInput': {
          'audio': {'data': base64Encode(block.buffer.asUint8List()), 'mimeType': 'audio/pcm;rate=16000'},
        },
      }));
  Timer? holdTimer;
  void resume(String why) {
    if (!holding) return;
    holding = false;
    holdTimer?.cancel();
    stdout.writeln('${t()}   (resume on $why, ${held.length} held blocks)');
    socket.send(jsonEncode({'realtimeInput': {'activityStart': <String, Object?>{}}}));
    for (final b in held) {
      send(b);
    }
    held.clear();
  }
  final waitDone = Platform.environment['WAIT'] == '1';
  socket.messages.listen((raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j.containsKey('setupComplete')) {
      stdout.writeln('${t()} setupComplete');
      ready.complete();
      return;
    }
    final c = j['serverContent'];
    if (c is Map<String, dynamic>) {
      final fin = c['inputTranscription'];
      final inter = c['interimInputTranscription'];
      if (fin is Map) stdout.writeln('${t()} FINAL [${fin['languageCode']}] ${fin['text']}');
      if (inter is Map) {
        interims++;
        final s = '${inter['text']}';
        if (interims % 10 == 1 || env['ALL'] == '1') stdout.writeln('${t()} interim #$interims (${s.length} chars) …${s.length > 60 ? s.substring(s.length - 60) : s}');
      }
      final other = c.keys.where((k) => k != 'inputTranscription' && k != 'interimInputTranscription').toList();
      if (other.isNotEmpty) stdout.writeln('${t()} serverContent ${other.join(',')}');
      if (c['generationComplete'] == true || c['turnComplete'] == true) resume('done');
      return;
    }
    stdout.writeln('${t()} ${raw.length > 200 ? raw.substring(0, 200) : raw}');
  }, onDone: () => stdout.writeln('${t()} closed ${socket.closeCode} ${socket.closeReason}'));
  socket.send(jsonEncode(setup));
  await ready.future;

  final analyzer = AudioAnalyzer();
  if (manual) socket.send(jsonEncode({'realtimeInput': {'activityStart': <String, Object?>{}}}));
  var spoken = Duration.zero;
  var quiet = Duration.zero;
  final start = DateTime.now();
  for (var i = 0, n = 0; i + kBlockSamples <= pcm.length; i += kBlockSamples, n++) {
    final wait = start.add(kBlockDuration * n).difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    final block = Int16List.fromList(pcm.sublist(i, i + kBlockSamples));
    final info = analyzer.analyze(block);
    if (info.isVoiced) {
      spoken += kBlockDuration;
      quiet = Duration.zero;
    } else {
      quiet += kBlockDuration;
    }
    if (holding) {
      held.add(block);
    } else {
      send(block);
    }
    if (!holding && flushAfter > Duration.zero && spoken >= flushAfter && quiet >= pause) {
      stdout.writeln('${t()} → ${manual ? 'activityEnd+Start' : 'audioStreamEnd'} (after ${spoken.inMilliseconds / 1000} s of speech)');
      if (manual && waitDone) {
        socket.send(jsonEncode({'realtimeInput': {'activityEnd': <String, Object?>{}}}));
        holding = true;
        holdTimer = Timer(Duration(milliseconds: int.tryParse(env['HOLD_MS'] ?? '') ?? 2500), () => resume('timeout'));
      } else if (manual) {
        socket.send(jsonEncode({'realtimeInput': {'activityEnd': <String, Object?>{}}}));
        socket.send(jsonEncode({'realtimeInput': {'activityStart': <String, Object?>{}}}));
      } else {
        socket.send(jsonEncode({'realtimeInput': {'audioStreamEnd': true}}));
      }
      spoken = Duration.zero;
    }
  }
  stdout.writeln('${t()} → end of file');
  socket.send(jsonEncode({'realtimeInput': manual ? {'activityEnd': <String, Object?>{}} : {'audioStreamEnd': true}}));
  await Future<void>.delayed(const Duration(seconds: 6));
  await socket.close();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  exit(0);
}
