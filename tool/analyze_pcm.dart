// Prints what the analyser hears in raw 16 kHz mono s16le files, one
// letter per second: S speech, M music, P phone, . silence, ? unknown.
//   dart run tool/analyze_pcm.dart file.raw [...]
import 'dart:io';
import 'dart:typed_data';

import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/types.dart';

void main(List<String> args) {
  for (final path in args) {
    final bytes = File(path).readAsBytesSync();
    final pcm = bytes.buffer.asInt16List(0, bytes.length ~/ 2);
    final a = AudioAnalyzer();
    final sw = Stopwatch()..start();
    final out = StringBuffer();
    var voiced = 0.0;
    var blocks = 0;
    for (var i = 0; i + kBlockSamples <= pcm.length; i += kBlockSamples) {
      final info = a.analyze(Int16List.sublistView(pcm, i, i + kBlockSamples));
      voiced += info.voiced;
      blocks++;
      if (blocks % 10 == 0) {
        out.write(switch (info.scene) {
          AudioScene.speech => 'S',
          AudioScene.music => 'M',
          AudioScene.phone => 'P',
      AudioScene.bed => 'B',
          AudioScene.silence => '.',
          AudioScene.unknown => '?',
        });
      }
    }
    final ms = sw.elapsedMilliseconds;
    stdout.writeln('${path.split('/').last.padRight(24)} $out  '
        'voiced ${(voiced / blocks).toStringAsFixed(2)}  '
        '${(blocks / 10)} s audio in $ms ms');
  }
}
