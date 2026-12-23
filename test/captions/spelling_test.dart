import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/dsp/flac.dart';
import 'package:tv_system/captions/spelling.dart';

import 'signals.dart';

void main() {
  final s = PashtoSpeller.parse(File('assets/ps_lexicon.bin').readAsBytesSync());

  test('the ye letters are written as Pashto needs them', () {
    expect(s.fix('دوی په کابل کی ژوند کوی.'), 'دوی په کابل کې ژوند کوي.');
    expect(s.fix('هغه وایی چی دا کار به وشی'), 'هغه وایي چې دا کار به وشي');
    expect(s.fix('د افغانستان د سوداګری او پانګونی خونه'), 'د افغانستان د سوداګرۍ او پانګونې خونه');
  });

  test('words that sound alike are told apart by their neighbours', () {
    expect(s.fix('په دې توکه د خلکو ستونزې حل کېږي'), contains('په دې توګه'));
    expect(s.fix('د ملي دفاع وزارت سرګندونه کړې ده'), contains('څرګندونه'));
  });

  test('right text, Dari, Arabic and English stay as they are', () {
    for (final t in [
      'د کابل ښاروالۍ وایي چې د ښار پاکول به پیل کړي.',
      'مردم افغانستان می‌گویند که این مشکل حل شود.',
      'بسم الله الرحمن الرحیم',
      'BBC News from London',
      '',
      '، ۱۲۳',
    ]) {
      expect(s.fix(t), t);
    }
  });

  test('sound is packed without loss', () async {
    final pcm = Int16List.fromList([...speechLike(1.3), ...List.filled(5000, 0), 32767, -32768, 32767, -32768]);
    // Without what nobody can hear it is a third smaller, and still FLAC.
    expect(flacBytes(pcm, keep: 48).length, lessThan(flacBytes(pcm).length));
    final f = flacBytes(pcm);
    expect(f.length, lessThan(pcm.length * 2));
    final dir = Directory.systemTemp.createTempSync();
    final file = File('${dir.path}/a.flac')..writeAsBytesSync(f);
    ProcessResult r;
    try {
      r = await Process.run('ffmpeg', ['-v', 'error', '-i', file.path, '-f', 's16le', '-'], stdoutEncoding: null);
    } on ProcessException {
      markTestSkipped('needs ffmpeg');
      return;
    } finally {
      dir.deleteSync(recursive: true);
    }
    expect(r.stderr, isEmpty);
    final back = Uint8List.fromList(r.stdout as List<int>);
    expect(back.buffer.asInt16List(), pcm);
  });
}
