import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/assembler.dart';
import 'package:tv_system/captions/types.dart';

void main() {
  late DateTime now;
  late List<CaptionLine> written;
  late CaptionAssembler a;

  setUp(() {
    now = DateTime(2026, 12, 22, 10);
    written = [];
    a = CaptionAssembler(onLine: written.add, clock: () => now);
  });

  test('finals join into a line that closes at the end of a sentence', () {
    a.addFinal('د کابل ښار کې نن');
    expect(a.lines, isEmpty);
    expect(a.open, 'د کابل ښار کې نن');
    a.addFinal('هوا ډېره سړه وه.');
    expect(a.lines.single.text, 'د کابل ښار کې نن هوا ډېره سړه وه.');
    expect(a.open, isEmpty);
    expect(written.single.text, a.lines.single.text);
  });

  test('a pause closes the line', () {
    a.addFinal('سلام او ښه راغلاست');
    now = now.add(const Duration(seconds: 2));
    a.tick();
    expect(a.lines, isEmpty);
    now = now.add(const Duration(seconds: 2));
    a.tick();
    expect(a.lines.single.text, 'سلام او ښه راغلاست');
  });

  test('interim text is replaced, and cleared by the final', () {
    a.setInterim('د افغانستان');
    a.setInterim('د افغانستان په');
    expect(a.interim, 'د افغانستان په');
    a.addFinal('د افغانستان په شمال کې');
    expect(a.interim, isEmpty);
    expect(a.open, 'د افغانستان په شمال کې');
  });

  test('model inventions on music and noise are dropped', () {
    expect(a.addFinal('Thanks for watching!'), isFalse);
    expect(a.addFinal('زیرنویس توسط امیر'), isFalse);
    expect(a.addFinal('...'), isFalse);
    expect(a.addFinal('[music]'), isFalse);
    expect(a.lines, isEmpty);
    expect(a.open, isEmpty);
  });

  test('exact repeats are dropped, also with other letter forms', () {
    expect(a.addFinal('ولسمشر نن وویل'), isTrue);
    // Arabic yeh/kaf and harakat instead of Persian forms.
    expect(a.addFinal('ولسمشر نَن وويل'), isFalse);
  });

  test('a clip that repeats the end of the previous one is trimmed', () {
    a.addFinal('نن په کابل کې د سولې غونډه جوړه شوه');
    a.addFinal('غونډه جوړه شوه او ګډونوالو وویل');
    expect(a.open, 'نن په کابل کې د سولې غونډه جوړه شوه او ګډونوالو وویل');
  });

  test('word loops are cut to two', () {
    a.addFinal('هو هو هو هو هو هو هو سمه ده');
    expect(a.open, 'هو هو سمه ده');
  });

  test('music and phone markers, one per episode', () {
    a.addFinal('خبرونه پای ته ورسېدل');
    a.setScene(AudioScene.music);
    // A moment of speech without text between two songs: still one marker.
    a.setScene(AudioScene.speech);
    a.setScene(AudioScene.music);
    expect(a.lines.map((l) => l.kind).toList(), [LineKind.speech, LineKind.music]);
    a.setScene(AudioScene.speech);
    a.addFinal('اوس بل سندره');
    a.setScene(AudioScene.music);
    expect(a.lines.map((l) => l.kind).toList(),
        [LineKind.speech, LineKind.music, LineKind.speech, LineKind.music]);
    a.setScene(AudioScene.phone);
    a.addFinal('سلام زه له کندهار څخه زنګ وهم', phone: true);
    a.flush();
    expect(a.lines.last.phone, isTrue);
    expect(a.lines[a.lines.length - 2].kind, LineKind.phone);
  });

  test('long text is split', () {
    for (var i = 0; i < 12; i++) {
      a.addFinal('دا یوه اوږده جمله ده $i');
    }
    expect(a.lines, isNotEmpty);
    expect(a.lines.every((l) => l.text.length < 140), isTrue);
  });

  test('latency is the median of the last finals', () {
    a.addFinal('یو', latency: const Duration(milliseconds: 800));
    a.addFinal('دوه کلمې', latency: const Duration(milliseconds: 1200));
    a.addFinal('درې کلمې دلته', latency: const Duration(milliseconds: 900));
    expect(a.latency, const Duration(milliseconds: 900));
  });

  test('keeps at most maxLines lines', () {
    final small = CaptionAssembler(maxLines: 5, clock: () => now);
    for (var i = 0; i < 20; i++) {
      small.addFinal('جمله شمېره $i پای ته ورسېده.');
    }
    expect(small.lines.length, 5);
  });

  test('normalizeForCompare', () {
    expect(normalizeForCompare('  «سلام»،  ملګرو!  '), 'سلام ملګرو');
    expect(normalizeForCompare('كتاب'), normalizeForCompare('کتاب'));
  });

  test('a long final becomes several lines, cut after a sentence', () {
    const long = 'د نبي کریم روش او طریقه په کور کې هغه مطالعه کړه که چیرته دغه مطالعه عامه شي. '
        'او پلار هم مطالعه کړي، زامن هم مطالعه کړي، لورګانې هم مطالعه کړي او په کورنۍ کې '
        'د دې مطالعې دود عام شي. یو یې مطالعه کړي، یو یې زده کړي، یو یې ووایي په کورنۍ کې '
        'هغه بیا د نورو ته ښودلی شي';
    a.addFinal(long);
    a.flush();
    expect(a.lines.length, greaterThan(2));
    for (final l in a.lines) {
      expect(l.text.length, lessThanOrEqualTo(CaptionAssembler.maxLineChars));
    }
    expect(a.lines.first.text.endsWith('.'), isTrue);
    expect(a.lines.map((l) => l.text).join(' '), long);
  });

  test('split points: sentence end, then comma, then space', () {
    expect(CaptionAssembler.splitPoint('${'a' * 50}. ${'b' * 80}', 110), 51);
    expect(CaptionAssembler.splitPoint('${'a' * 50}، ${'b' * 80}', 110), 51);
    expect(CaptionAssembler.splitPoint('a ' * 70, 110), 109);
    expect(CaptionAssembler.splitPoint('x' * 200, 110), 110);
  });

  test('a long guess shows only its last words', () {
    final words = List.generate(80, (i) => 'کلمه$i').join(' ');
    a.setInterim(words);
    expect(a.interim, words);
    expect(a.interimShown.startsWith('… کلمه'), isTrue);
    expect(a.interimShown.length, lessThanOrEqualTo(142));
    expect(words.endsWith(a.interimShown.substring(2)), isTrue);
    a.setInterim('لنډ');
    expect(a.interimShown, 'لنډ');
  });

  test('a piece that starts with a comma, or inside a joined word, reads right', () {
    a.addFinal('د ژوند د سوکالۍ');
    a.addFinal('، دا یو بنیادی');
    expect(a.open, 'د ژوند د سوکالۍ دا یو بنیادی');
    a.addFinal('\u200cترین اصل دی');
    expect(a.open, 'د ژوند د سوکالۍ دا یو بنیادی\u200cترین اصل دی');
    expect(a.addFinal('، '), isFalse);
  });
}
