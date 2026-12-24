// Feeds a raw 16 kHz mono s16 recording through the app's analyser and
// GeminiLiveEngine at real-time pace and prints, for every turn, the last
// interim text the viewer saw next to the final text that was kept, so a
// final that loses words shows at once:
//
//   GEMINI_API_KEY=... dart run tool/turn_trace.dart FILE [seconds]
//
// Env: LAT_MS adds that much delay to every message in each direction
// (a slow phone network), UP_KBPS limits the upload rate, MODEL picks the
// Live model.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:tv_system/captions/assembler.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/net/live_socket.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  final key = env['GEMINI_API_KEY'] ?? '';
  final bytes = File(args[0]).readAsBytesSync();
  final limit = args.length > 1 ? int.parse(args[1]) : 1 << 30;
  final pcm = Int16List.sublistView(bytes, 0, bytes.length ~/ 2 * 2);
  final lat = Duration(milliseconds: int.tryParse(env['LAT_MS'] ?? '') ?? 0);
  final upKbps = int.tryParse(env['UP_KBPS'] ?? '') ?? 0;
  final model = env['MODEL'] ?? 'gemini-transcribe-live-1';
  final verbose = env['VERBOSE'] == '1';

  Future<LiveSocket> connect(Uri uri) async {
    final s = await connectLiveSocket(uri);
    return lat == Duration.zero && upKbps == 0 ? s : _SlowSocket(s, lat, upKbps);
  }

  final langs = [for (final l in (env['LANGS'] ?? '').split(',')) if (l.isNotEmpty) l];
  final engine = GeminiLiveEngine(GeminiLiveConfig(apiKey: key, model: model, languageCodes: langs), connect: connect);
  final t0 = DateTime.now();
  String t() => (DateTime.now().difference(t0).inMilliseconds / 1000).toStringAsFixed(1).padLeft(5);
  var lastInterim = '';
  var finals = 0;
  var interimWords = 0;
  var finalWords = 0;
  final all = StringBuffer();
  engine.events.listen((e) {
    switch (e) {
      case FinalText(:final text, :final latency):
        finals++;
        final iw = _words(lastInterim);
        final fw = _words(text);
        interimWords += iw;
        finalWords += fw;
        final flag = iw > 0 && fw < iw * 0.7 ? '  <<< LOST ${iw - fw} of $iw words' : '';
        stdout.writeln('${t()} FINAL (${latency?.inMilliseconds} ms) [$fw w]$flag\n'
            '        final:   $text\n        interim: $lastInterim');
        all.write('$text ');
        lastInterim = '';
      case InterimText(:final text):
        if (text.isNotEmpty) lastInterim = text;
        if (verbose && text.isNotEmpty) stdout.writeln('${t()}   ~ $text');
      case EngineStatus(:final state, :final message):
        stdout.writeln('${t()} status ${state.name} ${message ?? ''}');
      case EngineDebug(:final text):
        if (!text.startsWith('←') && !text.startsWith('→ setup')) stdout.writeln('${t()} debug $text');
      default:
        break;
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
      stdout.writeln('${t()} cut #${engine.turns} at ${(n / 10).toStringAsFixed(1)} s of audio (${info.scene.name})');
    }
  }
  for (var k = 0; k < 80; k++) {
    await Future<void>.delayed(kBlockDuration);
    final z = Int16List(kBlockSamples);
    engine.add(AudioBlock(pcm: z, startSample: 0, info: analyzer.analyze(z))..releasedAt = DateTime.now());
  }
  stdout.writeln('${t()} done: turns ${engine.turns}, finals $finals, '
      'words in last interims $interimWords, in finals $finalWords\nALL: ${all.toString().trim()}');
  await engine.stop();
  exit(0);
}

int _words(String s) => normalizeForCompare(s).split(' ').where((w) => w.isNotEmpty).length;

/// Delays every message by [lat] each way and paces uploads to [kbps].
class _SlowSocket implements LiveSocket {
  _SlowSocket(this._s, this._lat, this._kbps) {
    _s.messages.listen((m) => Timer(_lat, () => _in.add(m)), onDone: () => Timer(_lat, _in.close));
  }

  final LiveSocket _s;
  final Duration _lat;
  final int _kbps;
  final _in = StreamController<String>.broadcast();
  final _out = Queue<String>();
  bool _pumping = false;

  @override
  Stream<String> get messages => _in.stream;

  @override
  void send(String text) {
    _out.add(text);
    if (!_pumping) _pump();
  }

  Future<void> _pump() async {
    _pumping = true;
    while (_out.isNotEmpty) {
      final m = _out.removeFirst();
      if (_kbps > 0) await Future<void>.delayed(Duration(microseconds: m.length * 8 * 1000 ~/ _kbps));
      Timer(_lat, () => _s.send(m));
    }
    _pumping = false;
  }

  @override
  Future<void> close([int? code, String? reason]) => _s.close(code, reason);

  @override
  int? get closeCode => _s.closeCode;

  @override
  String? get closeReason => _s.closeReason;
}
