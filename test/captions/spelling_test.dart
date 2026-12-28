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

  test('a rare word does not lose a consonant to a common one', () {
    const t = 'ټوله زندګي په لمنځو کې تېره کړې ده';
    expect(s.fix(t), t);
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

  test('a Dari line keeps its letters, also when it is short or shares words with Pashto', () {
    for (final t in [
      'زنده و سلامت باشین چرخی صاحب عزیز، صبح شما هم بخیر.',
      'خانم ناصری عزیز قسمی که خانم ناصری عزیز هم اشاره کردن',
      'او پودر می فروخت.',
      'او ملت آرام است.',
    ]) {
      expect(s.fix(t), t);
    }
    // What the speaker talks decides about the rest.
    expect(s.fix('بریم طرف تماس بعدی اول اون دکمه چی میشه', tongue: 'fa'), 'بریم طرف تماس بعدی اول اون دکمه چی میشه');
    expect(s.fix('هغه وایی چی دا کار به وشی', tongue: 'fa'), 'هغه وایي چې دا کار به وشي');
    expect(s.fix('استفاده کوی', tongue: 'ps'), 'استفاده کوي');
    expect(s.fix('استفاده کوی'), 'استفاده کوی');
    expect(s.fix('بلی تماس بعدی را جواب میتیم صبح شما بخیر', tongue: 'ps'), 'بلی تماس بعدی را جواب میتیم صبح شما بخیر');
    expect(s.fix('وعلیکم السلام ورحمت الله وبرکاته', tongue: 'ps'), 'وعلیکم السلام ورحمت الله وبرکاته');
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
