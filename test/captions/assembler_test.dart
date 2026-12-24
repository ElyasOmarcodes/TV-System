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

  group('an engine that knows the place of every word', () {
    const s = kSampleRate;

    /// A word each half second from [from].
    bool say(String text, double from) {
      final n = text.split(' ').length;
      final times = [for (var i = 0; i < n; i++) ((from + i * 0.5) * s).round()];
      return a.addFinal(text, from: times.first, to: times.last + s ~/ 2, times: times);
    }

    test('gives them to the line', () {
      say('د کابل ښار کې نن', 1);
      expect(a.openTimes, [1 * s, 1.5 * s, 2 * s, 2.5 * s, 3 * s]);
      say('هوا ډېره سړه وه.', 4);
      final line = a.lines.single;
      expect(line.text.split(' ').length, line.times!.length);
      expect(line.times!.last, 5.5 * s);
      expect(a.openTimes, isNull);
    });

    test('has heard what it says twice', () {
      expect(say('الله اکبر', 1), isTrue);
      expect(say('الله اکبر', 2.2), isTrue);
      expect(say('اکبر الله', 3.4), isTrue);
      expect(a.open, 'الله اکبر الله اکبر اکبر الله');
      expect(a.openTimes, hasLength(6));
    });

    test('mixed with text without places, nothing is claimed', () {
      say('د کابل ښار', 1);
      a.addFinal('کې نن', from: 3 * s, to: 4 * s);
      expect(a.openTimes, isNull);
    });
  });

  group('the second ear', () {
    const s = kSampleRate;
    CaptionLine made(String text, double from, double to, {bool phone = false, int? speaker}) => CaptionLine(
        id: -1,
        text: text,
        at: DateTime.fromMillisecondsSinceEpoch(0),
        state: TextState.verified,
        from: (from * s).round(),
        to: (to * s).round(),
        phone: phone,
        speaker: speaker);

    setUp(() => a
      ..refine = true
      ..byTime = true
      ..clockAt = (x) => now.add(Duration(milliseconds: x * 1000 ~/ s)));

    test('its lines take the place of the first ear\'s; what comes after stays', () {
      a
        ..addFinal('د لومړۍ جملې غلط متن.', from: 0, to: 4 * s)
        ..flush()
        ..addFinal('دوهمه غلطه جمله.', from: 5 * s, to: 9 * s)
        ..flush()
        ..addFinal('دا لا نه ده اورېدل شوې.', from: 12 * s, to: 16 * s)
        ..flush();
      expect(a.lines, hasLength(3));
      final id = a.lines.first.id;
      a.replace(0, 10 * s, [made('د لومړۍ جملې سم متن.', 0.2, 4, speaker: 1), made('دوهمه سمه جمله.', 5, 9, phone: true, speaker: 2)]);
      expect(a.lines.map((l) => l.text), ['د لومړۍ جملې سم متن.', 'دوهمه سمه جمله.', 'دا لا نه ده اورېدل شوې.']);
      expect(a.lines.first.id, id, reason: 'the same place on the screen');
      expect(a.lines.first.at.difference(now).inMilliseconds, closeTo(200, 60));
      expect(a.lines[1].phone, isTrue);
      expect(a.lines.last.state, TextState.checking);
      expect(written.map((l) => l.text), ['د لومړۍ جملې سم متن.', 'دوهمه سمه جمله.']);
    });

    test('a question the first ear never wrote gets its lines', () {
      a
        ..addFinal('سلام علیکم.', from: 0, to: 2 * s)
        ..flush()
        ..addFinal('ځواب دا دی.', from: 20 * s, to: 22 * s)
        ..flush();
      a.replace(0, 18 * s, [made('سلام علیکم.', 0, 2), made('زما پوښتنه دا ده چې حکم یې څه دی؟', 4, 16, phone: true)]);
      expect(a.lines.map((l) => l.text), ['سلام علیکم.', 'زما پوښتنه دا ده چې حکم یې څه دی؟', 'ځواب دا دی.']);
    });

    test('a sentence that is not over is heard again, and written to the file once', () {
      a.replace(0, 26 * s, [made('لومړۍ جمله پای ته ورسېده.', 1, 20), made('دوهمه جمله نیـ', 21, 25.5)], sure: 20 * s + s ~/ 2);
      expect(a.lines, hasLength(2));
      expect(written.map((l) => l.text), ['لومړۍ جمله پای ته ورسېده.']);
      a.replace(20 * s + s ~/ 2, 52 * s, [made('دوهمه جمله نیمه نه ده، ټوله ده.', 21, 30), made('درېیمه.', 48, 51)], sure: 47 * s);
      expect(a.lines.map((l) => l.text), ['لومړۍ جمله پای ته ورسېده.', 'دوهمه جمله نیمه نه ده، ټوله ده.', 'درېیمه.']);
      expect(written, hasLength(2));
      a.keepAll();
      expect(written, hasLength(3));
    });

    test('a passage that sets the one before right as well: the file goes on after it', () {
      a.replace(0, 26 * s, [made('سلام علیکم.', 0, 3), made('زه د زنګ وهونکي په توګه', 4, 7)]);
      expect(written, hasLength(2));
      // Heard again from 5 s on, with all that was missed.
      a.replace(5 * s, 50 * s, [made('پوښتم چې حکم یې څه دی؟', 5, 9), made('دا مې پوښتنه وه.', 10, 20), made('مننه.', 40, 44), made('بله خبره', 47, 50)], sure: 46 * s);
      expect(written.skip(2).map((l) => l.text), ['پوښتم چې حکم یې څه دی؟', 'دا مې پوښتنه وه.', 'مننه.']);
      a.replace(46 * s, 70 * s, [made('بله خبره دا ده.', 47, 55)]);
      a.replace(70 * s, 90 * s, [made('پای.', 71, 73)]);
      expect(written.skip(5).map((l) => l.text), ['بله خبره دا ده.', 'پای.']);
      expect(a.lines.map((l) => l.text), containsAllInOrder(['سلام علیکم.', 'دا مې پوښتنه وه.', 'مننه.', 'بله خبره دا ده.', 'پای.']));
    });

    test('a passage that begins inside a line leaves the words before', () {
      CaptionLine line(String text, List<double> at, double to) => made(text, at.first, to).copyWith(times: [for (final t in at) (t * s).round()], speaker: 3);
      a.replace(0, 26 * s, [line('ښه صبر وکړه بښنه غواړم مننه', [15, 15.4, 15.8, 16.3, 17, 17.4], 18)]);
      expect(written, hasLength(1));
      a.replace(17 * s, 50 * s, [line('مننه', [17.4], 18), line('یو ځای تللي وو', [20, 20.4, 21, 21.5], 22)]);
      // The last word is heard twice, but stands once, in its sentence.
      expect(a.lines.map((l) => l.text), ['ښه صبر وکړه بښنه مننه', 'یو ځای تللي وو']);
      expect(a.lines.first.times, hasLength(5));
      expect(written.map((l) => l.text), ['ښه صبر وکړه بښنه غواړم مننه', 'یو ځای تللي وو']);
    });

    test('two numbers that turn out to be one person', () {
      a.replace(0, 26 * s, [made('لومړۍ خبره.', 0, 4, speaker: 1), made('ځواب.', 5, 6, speaker: 2), made('دوهمه خبره.', 7, 9, speaker: 4)]);
      final before = a.revision;
      a.sameSpeaker(4, 1);
      expect(a.lines.map((l) => l.speaker), [1, 2, 1]);
      expect(a.revision, greaterThan(before));
      expect(written, hasLength(3));
    });

    test('a voice that turns out to be a caller has the mark from its first word', () {
      CaptionLine of(int speaker, String text, double from, double to, {bool phone = false}) => made(text, from, to).copyWith(speaker: speaker, phone: phone);
      final mark = CaptionLine(id: -1, text: phoneMark, at: DateTime(1970), kind: LineKind.phone, state: TextState.verified, from: 30 * s, to: 30 * s);
      a.replace(0, 26 * s, [of(1, 'بل اورېدونکی لرو.', 0, 4), of(2, 'السلام علیکم.', 5, 6), of(1, 'وعلیکم السلام.', 7, 9), of(2, 'زه له کندهاره یم.', 10, 14)]);
      a.replace(26 * s, 50 * s, [mark, of(2, 'پوښتنه لرم.', 30, 34, phone: true), of(1, 'مهرباني.', 35, 36)]);
      a.overPhone(2, 0);
      expect(a.lines.map((l) => l.kind == LineKind.phone ? '📞' : '${l.speaker}${l.phone ? ' phone' : ''}'),
          ['1', '📞', '2 phone', '1', '2 phone', '2 phone', '1']);
      // The file keeps its order, and has the mark once.
      expect(written.where((l) => l.kind == LineKind.phone), hasLength(1));
      expect(written, hasLength(7));
      // Said again, it changes nothing.
      final before = a.revision;
      a.overPhone(2, 0);
      expect(a.revision, before);
    });

    test('late words of the first ear do not come back', () {
      a.replace(0, 26 * s, [made('د کابل په ښار کې نن هوا ښه وه.', 1, 25)]);
      expect(a.addFinal('د کابل په ښار کې هوا', from: 2 * s, to: 20 * s), isFalse);
      expect(a.lines, hasLength(1));
      // The line that was open is cut where the hearing ended.
      a.addFinal('نوې خبره', from: 27 * s, to: 29 * s);
      expect(a.open, 'نوې خبره');
      a.replace(26 * s, 30 * s, [made('نوې سمه خبره.', 27, 29)]);
      expect(a.open, isEmpty);
      expect(a.lines.last.text, 'نوې سمه خبره.');
    });
  });

  test('a refrain with new sound stays; an echo of it does not', () {
    const s = kSampleRate;
    expect(a.addFinal('فبای الاء ربکما تکذبان', from: 0, to: 5 * s), isTrue);
    expect(a.addFinal('فاذا انشقت السماء', from: 5 * s, to: 10 * s), isTrue);
    expect(a.addFinal('فبای الاء ربکما تکذبان', from: 10 * s, to: 15 * s), isTrue);
    expect(a.addFinal('فبای الاء ربکما تکذبان', from: 15 * s, to: 16 * s), isFalse);
    expect(a.addFinal('فاذا انشقت السماء', from: 8 * s, to: 9 * s), isFalse);
    expect('فبای'.allMatches([for (final l in a.lines) l.text, a.open].join(' ')).length, 2);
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

  test('a very long final becomes several lines, cut after a sentence', () {
    const long = 'د نبي کریم روش او طریقه په کور کې هغه مطالعه کړه که چیرته دغه مطالعه عامه شي. '
        'او پلار هم مطالعه کړي، زامن هم مطالعه کړي، لورګانې هم مطالعه کړي او په کورنۍ کې '
        'د دې مطالعې دود عام شي. یو یې مطالعه کړي، یو یې زده کړي، یو یې ووایي په کورنۍ کې '
        'هغه بیا د نورو ته ښودلی شي، او بیا د کلي نورو کورونو ته هم دا دود ورسیږي او ټولنه پرې ښه شي';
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

  test('a checked line shows its streaming text until the check, then the checked text', () {
    final closed = <CaptionLine>[];
    a
      ..refine = true
      ..onClosed = closed.add;
    a.addFinal('رب ذوالجلال وای که خبره پټوئی', segment: 0);
    a.addFinal('که ښکاره کوی الله تعالی ته دواړه یو شان دی.', segment: 1);
    expect(closed, hasLength(1));
    final line = closed.single;
    expect(line.segments, [0, 1]);
    expect(a.lines.single.state, TextState.checking);
    expect(written, isEmpty); // the file waits for the check
    expect(a.revise(line.id, 'رب ذوالجلال وايي که خبره پټوئ که ښکاره کوئ الله تعالی ته دواړه یو شان دي.', model: 'm'), isTrue);
    expect(a.lines.single.state, TextState.verified);
    expect(a.lines.single.text, startsWith('رب ذوالجلال وايي'));
    expect(a.lines.single.liveText, startsWith('رب ذوالجلال وای که'));
    expect(written.single.text, startsWith('رب ذوالجلال وايي'));
    expect(a.revise(line.id, 'again'), isFalse); // only once
  });

  test('the transcript is written in spoken order, whichever check ends first', () {
    final closed = <CaptionLine>[];
    a
      ..refine = true
      ..onClosed = closed.add;
    a.addFinal('لومړۍ جمله دلته پای ته رسېږي.', segment: 0);
    a.addFinal('دویمه جمله هم دلته پای ته رسېږي.', segment: 1);
    a.addFinal('درېیمه جمله هم پای ته ورسېده.', segment: 2);
    expect(closed, hasLength(3));
    a.keep(closed[2].id);
    a.revise(closed[1].id, 'دویمه جمله هم دلته پای ته رسیږي.');
    expect(written, isEmpty);
    a.revise(closed[0].id, 'لومړۍ جمله دلته پای ته رسیږي.');
    expect(written.map((l) => l.text), ['لومړۍ جمله دلته پای ته رسیږي.', 'دویمه جمله هم دلته پای ته رسیږي.', 'درېیمه جمله هم پای ته ورسېده.']);
    expect(written.last.state, TextState.kept);
  });

  test('text without its audio is not checked; a line is made of whole pieces', () {
    final closed = <CaptionLine>[];
    a
      ..refine = true
      ..onClosed = closed.add;
    a.addFinal('یوه ټوټه چې غږ یې نشته', segment: null);
    a.flush();
    expect(closed, isEmpty);
    expect(a.lines.single.state, TextState.live);
    // A piece that does not fit starts a new line instead of being cut.
    a.addFinal('د هېواد په شمال کې نن سهار باران وشو او ډېری لارې د خلکو پر مخ بندې شوې', segment: 5);
    a.addFinal('د کابل ښاروالۍ ویلي چې کارکوونکي یې د لارو د پرانیستلو لپاره کار کوي', segment: 6);
    expect(closed.single.segments, [5]);
    expect(a.open, startsWith('د کابل ښاروالۍ'));
  });

  test('a check that hears nothing in a short line removes it', () {
    final closed = <CaptionLine>[];
    a
      ..refine = true
      ..onClosed = closed.add;
    a.addFinal('ها', segment: 0);
    a.flush();
    a.revise(closed.single.id, '');
    expect(a.lines, isEmpty);
  });

  test('an unheard mark waits for the check: filled in from the audio, or gone', () {
    final closed = <CaptionLine>[];
    a
      ..refine = true
      ..onClosed = closed.add;
    // Without audio nothing could fill it in.
    expect(a.addFinal('…'), isFalse);
    expect(a.addFinal('…', segment: 1), isTrue);
    a.flush();
    expect(a.lines.single.text, '…');
    expect(a.lines.single.state, TextState.checking);
    a.revise(closed.last.id, 'په کابل کې نن باران ورېږي');
    expect(a.lines.single.text, 'په کابل کې نن باران ورېږي');
    expect(a.lines.single.state, TextState.verified);
    // Not filled in: the mark goes away with its line.
    a.addFinal('…', segment: 2);
    a.flush();
    a.keep(closed.last.id);
    expect(a.lines, hasLength(1));
    expect(written.map((l) => l.text), ['په کابل کې نن باران ورېږي']);
  });

  test('a line that is not checked shows no unheard mark; code and markup are never text', () {
    a.addFinal('د ښار خبرونه اورئ', segment: 3);
    a.addFinal('…', segment: 4);
    a.flush();
    expect(a.lines.single.text, 'د ښار خبرونه اورئ');
    expect(a.addFinal('*`Step 1: `dp` = min cost to reach `(i, j)`*'), isFalse);
    a.setInterim('`dp` = min cost');
    expect(a.interim, isEmpty);
  });
}
