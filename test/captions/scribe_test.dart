import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/arabic.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/dsp/voices.dart';
import 'package:tv_system/captions/engines/second_ear.dart';
import 'package:tv_system/captions/quran.dart';
import 'package:tv_system/captions/recent_audio.dart';
import 'package:tv_system/captions/scribe.dart';
import 'package:tv_system/captions/types.dart';
import 'package:tv_system/captions/word_times.dart';

import 'signals.dart' as sound;

const s = kSampleRate;

/// The words of [text], one after the other between two seconds.
HeardPart say(String voice, String text, double from, double to) {
  final words = text.split(' ');
  final all = text.length + 1;
  var at = 0;
  return HeardPart(voice, [
    for (final w in words)
      () {
        final a = from + (to - from) * at / all;
        at += w.length + 1;
        return HeardWord(w, (a * s).round(), ((from + (to - from) * at / all) * s).round() - s ~/ 50);
      }(),
  ]);
}

/// Sound that was heard: the real analyser's picture of it. ([music]: from
/// this second on the net hears music.)
RecentAudio heard(List<Int16List> parts, {double music = double.infinity}) {
  final r = RecentAudio();
  final a = AudioAnalyzer();
  var at = 0;
  for (final b in sound.blocks(sound.concat(parts))) {
    var i = a.analyze(b);
    if (at >= music * s) {
      i = BlockInfo(db: i.db, voiced: i.voiced, scene: AudioScene.music, speechScore: 0.1, musicScore: 0.95, sketch: i.sketch);
    }
    r.add(AudioBlock(pcm: b, startSample: at, info: i));
    at += b.length;
  }
  return r;
}

/// Sound with only its analysis: music or not.
RecentAudio analysed(double seconds, {double music = 0}) {
  final r = RecentAudio();
  for (var i = 0; i < seconds * 10; i++) {
    r.add(AudioBlock(
        pcm: Int16List(kBlockSamples),
        startSample: i * kBlockSamples,
        info: BlockInfo(
            db: -20, voiced: 1, scene: music > 0.8 ? AudioScene.music : AudioScene.speech, speechScore: 1 - music, musicScore: music)));
  }
  return r;
}

void main() {
  final quran = Quran.parse(File('assets/quran.txt').readAsStringSync());
  List<CaptionLine> speech(List<CaptionLine> l) => [for (final x in l) if (x.kind == LineKind.speech) x];

  group('voices', () {
    Uint8List sketch(Int16List pcm) => [for (final b in heard([pcm]).between(0, 1 << 40)) b.info.sketch!]
        .fold(BytesBuilder(), (b, x) => b..add(x))
        .takeBytes();

    test('the same voice is found again, another one gets its own number', () {
      final book = VoiceBook();
      HeardVoice v(int seed, {int at = 0}) {
        final k = sketch(sound.speechLike(8.0 + at, seed: seed));
        return HeardVoice(VoicePrint.of(k), ToneEdge()..add(k));
      }

      final one = book.meet({'spk:0': v(3), 'spk:1': v(11)}, 8 * s);
      expect(one['spk:0'], isNot(one['spk:1']));
      // In the next answer the second one speaks first.
      final two = book.meet({'spk:0': v(11, at: 3), 'spk:1': v(3, at: 3)}, 20 * s);
      expect(two['spk:0'], one['spk:1']);
      expect(two['spk:1'], one['spk:0']);
      // Too short to tell, and only in the part that is heard once more.
      final few = HeardVoice(VoicePrint.of(Uint8List(0)), ToneEdge());
      expect(book.meet({'spk:0': few}, 30 * s)['spk:0'], isNull);
      expect(book.meet({'spk:0': v(29)}, 40 * s, known: const {})['spk:0'], isNull);
      expect(book.voices, hasLength(2));
    });

    test('a few words that sounded like nobody belong to a voice that is heard at length later', () {
      HeardVoice piece(double seconds, double other, {Map<int, double> shared = const {}}) {
        final own = sound.speechLike(seconds, seed: 3);
        final k = sketch(other == 0 ? own : sound.mixed(own, sound.speechLike(seconds, seed: 19, level: other)));
        return HeardVoice(VoicePrint.of(k), ToneEdge()..add(k), shared: shared);
      }

      for (final together in [false, true]) {
        final book = VoiceBook();
        final first = piece(12, 0), few = piece(4, 0.25);
        if (together) {
          expect(book.meet({'spk:0': first, 'spk:1': few}, 12 * s), {'spk:0': 1, 'spk:1': 2});
        } else {
          book.meet({'spk:0': first}, 12 * s);
          expect(book.meet({'spk:0': few}, 16 * s), {'spk:0': 2});
        }
        expect(book.joined, isEmpty);
        expect(book.meet({'spk:0': piece(16, 0.1, shared: {1: 5})}, 32 * s), {'spk:0': 1});
        // (Two who spoke in one passage are two.)
        expect(book.joined, together ? isEmpty : [(2, 1)]);
        expect(book.voices, hasLength(together ? 2 : 1));
      }
    });

    test('a caller over music is one, too: no ground tone comes with the words', () {
      final music = sound.musicLike(10, level: 0.012);
      ToneEdge edge(Int16List pcm) => ToneEdge()..add(sketch(sound.mixed(pcm, music)));
      final caller = edge(sound.speechLike(10, seed: 11, phone: true, level: 0.5)), presenter = edge(sound.speechLike(10, level: 0.5));
      expect(caller.lift!.share, lessThan(0.2));
      expect(caller.telephone(), isNot(PhoneSign.none));
      expect(presenter.telephone(), PhoneSign.none);
      // Nothing at both ends needs no answer.
      expect((ToneEdge()..add(sketch(sound.speechLike(20, phone: true)))).certain, isTrue);
      expect((ToneEdge()..add(sketch(sound.speechLike(20)))).certain, isFalse);
    });

    test('a telephone has no high tones', () {
      PhoneSign? phone(Int16List pcm) => (ToneEdge()..add(sketch(pcm))).telephone();
      expect(phone(sound.speechLike(8)), PhoneSign.none);
      expect(phone(sound.speechLike(8, phone: true)), PhoneSign.dull);
      expect(phone(sound.speechLike(0.5, phone: true)), isNull);
    });
  });

  test('a call: the caller has the mark and a number, the mark stands once', () {
    final recent = heard([
      sound.speechLike(12, seed: 3), //
      sound.speechLike(14, seed: 11, phone: true),
      sound.speechLike(6, seed: 3),
      sound.speechLike(8, seed: 11, phone: true),
    ]);
    final scribe = Scribe(recent);
    final lines = scribe.write(
        Hearing(from: 0, to: 40 * s, parts: [
          say('spk:0', 'درنو اورېدونکو زموږ د پوښتنو خپرونې ته ښه راغلاست. لومړۍ اړیکه له کابل څخه لرو.', 0.5, 11.5),
          say('spk:1', 'السلام علیکم مفتي صاحب. زما پوښتنه دا ده چې د سفر لمونځ څنګه ادا کېږي؟', 12.5, 25.5),
          say('spk:0', 'وعلیکم السلام، پوښتنه مو واورېدل شوه.', 26.5, 31.5),
          say('spk:1', 'ډېره مننه، خدای پامان.', 32.5, 39.5),
        ]),
        const []);
    final said = speech(lines);
    expect([for (final l in said) if (l.phone) l.text].join(' '), 'السلام علیکم مفتي صاحب. زما پوښتنه دا ده چې د سفر لمونځ څنګه ادا کېږي؟ ډېره مننه، خدای پامان.');
    expect({for (final l in said) if (l.phone) l.speaker}, {2});
    expect({for (final l in said) if (!l.phone) l.speaker}, {1});
    final marks = [for (final l in lines) if (l.kind == LineKind.phone) l];
    expect(marks.single.from, closeTo(12.5 * s, s ~/ 10));
    expect(lines.indexOf(marks.single), lines.indexWhere((l) => l.phone) - 1);
  });

  test('a call that goes on when somebody tunes in: the first voice is a caller, before anybody answers', () {
    final call = heard([sound.speechLike(16, seed: 11, phone: true), sound.speechLike(8, seed: 3)]);
    final lines = Scribe(call).write(
        Hearing(from: 0, to: 16 * s, parts: [say('spk:0', 'نو زما پوښتنه همدا وه چې که څوک په سفر کې وي او اوبه ونه مومي، څه به کوي؟', 0.5, 15.5)]), const []);
    expect(lines.first.kind, LineKind.phone);
    expect(speech(lines).every((l) => l.phone), isTrue);
  });

  test('somebody whose voice was not known for a call: what they said before is told as well', () {
    final recent = heard([
      sound.speechLike(12, seed: 3), //
      sound.speechLike(9, seed: 11, phone: true),
      sound.speechLike(5, seed: 11, phone: true),
      sound.speechLike(8, seed: 3),
    ]);
    final scribe = Scribe(recent);
    scribe.write(Hearing(from: 0, to: 12 * s, parts: [say('spk:0', 'درنو اورېدونکو زموږ خپرونې ته ښه راغلاست.', 0.5, 11.5)]), const []);
    expect(scribe.callers, isEmpty);
    final lines = scribe.write(
        Hearing(from: 12 * s, to: 34 * s, parts: [
          say('spk:0', 'زما پوښتنه دا ده چې د سفر لمونځ څنګه ادا کېږي؟', 12.5, 25.5),
          say('spk:1', 'وعلیکم السلام، پوښتنه مو واورېدل شوه.', 26.5, 33),
        ]),
        const []);
    expect(speech(lines).where((l) => l.phone).map((l) => l.speaker), everyElement(2));
    expect(scribe.callers, [2]);
  });

  test('one person in the studio, and a dull recording nobody answers, are no calls', () {
    final studio = heard([sound.speechLike(20, seed: 3)]);
    expect(Scribe(studio).write(Hearing(from: 0, to: 20 * s, parts: [say('spk:0', 'سلام، دا زموږ د ټلیفون شمېره ده.', 1, 19)]), const []).any((l) => l.phone), isFalse);
    // A narrow station: everything it sends is dull.
    final narrow = heard([sound.speechLike(12, seed: 3, phone: true), sound.speechLike(12, seed: 11, phone: true)]);
    final lines = Scribe(narrow).write(
        Hearing(from: 0, to: 24 * s, parts: [say('spk:0', 'سلام درنو اورېدونکو.', 1, 11), say('spk:1', 'وعلیکم السلام.', 13, 23)]), const []);
    expect(lines.any((l) => l.phone), isFalse);
    expect({for (final l in lines) l.speaker}, {1, 2});
  });

  test('sung words are a nasheed; a speaker over music is not', () {
    const verse = 'زموږ د زړه سرودونه د وطن په لور ځي';
    final song = Scribe(analysed(30, music: 0.95));
    final sung = song.write(Hearing(from: 0, to: 30 * s, parts: [say('spk:0', verse, 1, 8), say('spk:0', verse, 9, 16)]), const []);
    expect(speech(sung).every((l) => l.manner == Manner.nasheed && l.speaker == null), isTrue);
    expect(speech(sung).every((l) => l.text.length <= 64), isTrue);
    final news = Scribe(analysed(30, music: 0.7));
    final talk = news.write(Hearing(from: 0, to: 30 * s, parts: [say('spk:0', 'د کابل راډیو خبرونه اورئ، لومړی د خبرونو سرټکي وړاندې کوو.', 1, 6)]), const []);
    expect(speech(talk).single.manner, Manner.talk);
  });

  test('slow questions over music are no nasheed: the pauses are in the words', () {
    // Five words a breath, and a pause of a second and a half after it.
    HeardPart ask(String voice, String text, double from) {
      var at = from;
      var i = 0;
      return HeardPart(voice, [
        for (final w in text.split(' '))
          () {
            final a = at;
            at += w.length * 0.08 + (++i % 5 == 0 ? 1.5 : 0);
            return HeardWord(w, (a * s).round(), (at * s).round());
          }(),
      ]);
    }

    final lines = speech(Scribe(analysed(40, music: 0.95)).write(
      Hearing(from: 0, to: 40 * s, parts: [
        ask('spk:0', 'ښه ته راته ووایه هغه نبي څوک وو چې د ابو الانبیا لقب ورکول شوی وو؟', 1),
        say('spk:1', 'زما نبي؟', 18, 19.6),
        ask('spk:0', 'هو د هغه نبي نوم څه دی ادریس علیه السلام که ابراهیم علیه السلام؟', 20),
        say('spk:1', 'ابراهیم علیه السلام.', 33, 36),
      ]),
      const [],
    ));
    expect({for (final l in lines) l.manner}, {Manner.talk});
    // Few words between sung ones are sung.
    final song = speech(Scribe(analysed(40, music: 0.95)).write(
      Hearing(from: 0, to: 40 * s, parts: [
        say('spk:0', 'زموږ د زړه سرودونه د وطن په لور ځي', 1, 9),
        say('spk:1', 'د وطن په لور', 12, 14.5),
        say('spk:0', 'زموږ د زړه سرودونه د وطن په لور ځي', 17, 25),
      ]),
      const [],
    ));
    expect({for (final l in song) l.manner}, {Manner.nasheed});
  });

  test('a presenter who reads out a list slowly over music is known by the voice', () {
    const list = 'عصري لکه جغرافیه تاریخ بیولوژي فزیک پښتو ریاضي مدني معلومات';
    for (final (seed, manner) in [(3, Manner.talk), (11, Manner.nasheed)]) {
      final scribe = Scribe(heard([sound.speechLike(14, seed: 3), sound.speechLike(16, seed: seed)], music: 14));
      final talk = scribe.write(
          Hearing(from: 0, to: 14 * s, parts: [say('spk:0', 'درنو اورېدونکو زموږ د نن ورځې سیالۍ ته ښه راغلاست وایو، پوښتنې له لسو برخو څخه دي، هره برخه چې غواړئ انتخابولی یې شئ او موږ ته زنګ راووهئ. مهرباني وکړئ لږ انتظار وباسئ چې لومړی زنګ وصل شي.', 0.5, 13.5)]), const []);
      expect(speech(talk).map((l) => l.speaker), everyElement(1));
      // Heard twice: the second time it is no refrain either.
      for (var i = 0; i < 2; i++) {
        final read = speech(scribe.write(Hearing(from: 14 * s, to: 30 * s, parts: [say('spk:0', list, 15.5, 24)]), const []));
        expect(read.map((l) => l.manner), everyElement(manner));
        expect(read.map((l) => l.speaker), everyElement(manner == Manner.talk ? 1 : null));
      }
    }
  });

  test('a list has a comma and a pause after every word: that is no melody', () {
    HeardPart list(String text, double from) {
      var at = from;
      return HeardPart('spk:0', [
        for (final w in text.split(' '))
          () {
            final a = at;
            at += w.length * 0.08 + (w.endsWith('،') ? 0.6 : 0);
            return HeardWord(w, (a * s).round(), (at * s).round());
          }(),
      ]);
    }

    final lines = speech(Scribe(analysed(30, music: 0.95))
        .write(Hearing(from: 0, to: 30 * s, parts: [list('زموږ برخې دا دي جغرافیه، تاریخ، بیولوژي، فزیک، پښتو، ریاضي، مدني معلومات او داسې نور', 1)]), const []));
    expect({for (final l in lines) l.manner}, {Manner.talk});
  });

  test('a recited verse stands as in the Quran, with its place; a quoted one stays with its speaker', () {
    final scribe = Scribe(analysed(60), quran: () => quran);
    final lines = speech(scribe.write(
        Hearing(from: 0, to: 60 * s, parts: [
          say('spk:0', 'بسم الله الرحمن الرحیم انا اعطیناک الکوثر فصل لربک وانحر ان شانئک هو الابتر', 1, 16),
          say('spk:1', 'الله تعالی فرمایي انا اعطیناک الکوثر یعنې موږ تاته کوثر درکړی دی.', 20, 26),
        ]),
        const []));
    expect(lines.first.manner, Manner.quran);
    expect(lines.first.speaker, isNull);
    expect(lines.first.text, contains('﴿'));
    expect(lines.where((l) => l.manner == Manner.quran).map((l) => l.place).join(), contains('الكوثر'));
    final quoted = lines.lastWhere((l) => l.text.contains('﴿'));
    expect(quoted.manner, Manner.talk);
    expect(quoted.text, contains('یعنې'));
    // Every word still has its place in the sound.
    for (final l in lines) {
      expect(l.times, hasLength(l.text.split(' ').length));
      expect([...l.times!]..sort(), l.times);
    }
  });

  test('the spelling follows the language of the speaker, not of the single line', () {
    final asked = <String, String?>{};
    final scribe = Scribe(heard([sound.speechLike(20, seed: 3), sound.speechLike(20, seed: 11)]), spell: (t, {tongue}) {
      asked[t] = tongue;
      return t;
    });
    scribe.write(
        Hearing(from: 0, to: 40 * s, parts: [
          say('spk:0', 'شما باید این برنامه را در خانه با فامیل خود ببینید که بسیار خوب است.', 1, 18),
          say('spk:1', 'زموږ په خپرونه کې نن د روغتیا په اړه خبرې کوو، تاسو څه پوښتنه لرئ؟', 21, 38),
        ]),
        const []);
    scribe.write(Hearing(from: 40 * s, to: 50 * s, parts: [say('spk:0', 'سلامت باشین ناصری صاحب.', 41, 44)], before: [say('spk:0', 'بسیار خوب است.', 14, 18)]), const []);
    expect(asked.entries.where((e) => e.key.startsWith('شما')).map((e) => e.value), everyElement('fa'));
    expect(asked.entries.where((e) => e.key.startsWith('زموږ')).map((e) => e.value), everyElement('ps'));
    expect(asked['سلامت باشین ناصری صاحب.'], 'fa');
  });

  test('a recognizer that repeats itself is cut short, a refrain is not', () {
    final loop = say('spk:0', List.filled(12, 'هغه وخت').join(' '), 1, 4);
    final refrain = say('spk:0', List.filled(3, 'الله اکبر').join(' '), 6, 12);
    final lines = speech(Scribe(analysed(14)).write(Hearing(from: 0, to: 14 * s, parts: [loop, refrain]), const []));
    expect(lines.first.text, 'هغه وخت');
    expect(lines.last.text, 'الله اکبر الله اکبر الله اکبر');
  });

  test('what only the first ear understood is kept in its place', () {
    CaptionLine first(String text, double a, double b) =>
        CaptionLine(id: 7, text: text, at: DateTime(2026), from: (a * s).round(), to: (b * s).round(), state: TextState.checking);
    final lines = speech(Scribe(analysed(30)).write(
      Hearing(from: 0, to: 30 * s, parts: [say('spk:0', 'دا لومړۍ جمله ده.', 0.5, 5), say('spk:0', 'دا وروستۍ جمله ده.', 24, 29.5)]),
      [first('دا لومړۍ جمله ده.', 0.5, 5), first('یوازې لومړي غوږ دا خبره واورېدله.', 9, 16)],
    ));
    expect(lines.map((l) => l.text), ['دا لومړۍ جمله ده.', 'یوازې لومړي غوږ دا خبره واورېدله.', 'دا وروستۍ جمله ده.']);
    expect(lines[1].state, TextState.kept);
  });

  test('the words of a caller that only the first ear has carry the mark of the call, too', () {
    CaptionLine first(String text, double a, double b) =>
        CaptionLine(id: 7, text: text, at: DateTime(2026), from: (a * s).round(), to: (b * s).round(), state: TextState.checking);
    final call = heard([
      sound.speechLike(9, seed: 3),
      sound.speechLike(30, seed: 11, phone: true),
      sound.speechLike(8, seed: 3),
    ]);
    final hearing = Hearing(from: 0, to: 47 * s, parts: [
      say('spk:0', 'بریم طرف یک تماس، السلام علیکم بفرمایید.', 0.5, 8.5),
      say('spk:1', 'علیکم السلام من از کابل هستم و از شما یک سوال دارم.', 9.5, 19),
      say('spk:0', 'تشکر از شما که با ما تماس گرفتید.', 39.5, 46),
    ]);
    final lines = speech(Scribe(call).write(hearing, [first('در خانه ما برق نیست و کسی به ما جواب نمی‌دهد.', 22, 36)]));
    final kept = lines.singleWhere((l) => l.state == TextState.kept);
    expect(kept.phone, isTrue);
    expect(kept.speaker, 2);
    // Pashto in the middle of all this Dari: made up.
    final made = speech(Scribe(call).write(hearing, [first('وګړي چې د قران او سنتو په رڼا کې د ژوندون په اړه خبرې کوي', 22, 36)]));
    expect(made.any((l) => l.state == TextState.kept), isFalse);
  });

  test('long speech is cut where it can breathe', () {
    const text = 'نن په کابل کې د اسلامي امارت د کابینې غونډه وشوه او په دې غونډه کې د هېواد د اقتصادي پراختیا په اړه بېلابېل بحثونه تر سره شول، '
        'او د غونډې ګډونوالو د بندونو او سړکونو د جوړولو په اړه خپل نظرونه شریک کړل او پرېکړه یې وکړه چې کارونه به ژر پیل شي.';
    final lines = Scribe.linesOf(say('spk:0', text, 0, 24).words);
    expect(lines.length, inInclusiveRange(3, 4));
    for (final l in lines) {
      expect(l.map((w) => w.text).join(' ').length, lessThanOrEqualTo(Scribe.maxChars));
      expect(l.length, greaterThan(4));
    }
    for (final l in lines.take(lines.length - 1)) {
      expect(l.last.text, isNot(anyOf('د', 'په', 'او', 'چې')));
    }
    expect(lines.expand((l) => l).map((w) => w.text).join(' '), text);
  });

  test('the end of a passage is heard again: nothing of it is remembered twice', () {
    final recent = heard([sound.speechLike(20, seed: 3), sound.speechLike(20, seed: 11), sound.speechLike(20, seed: 3)]);
    final scribe = Scribe(recent);
    scribe.write(
        Hearing(from: 0, to: 26 * s, sure: 20 * s, parts: [say('spk:0', 'لومړی ویاند اوږدې خبرې کوي او بیا چپ کېږي.', 1, 19), say('spk:1', 'دوهم', 21, 25)]),
        const []);
    final lines = speech(scribe.write(
        Hearing(from: 20 * s, to: 60 * s, before: [say('spk:0', 'خبرې کوي او بیا چپ کېږي.', 8, 19)], start: 5 * s, parts: [
          say('spk:1', List.filled(5, 'دوهم ویاند ځواب ورکوي او خپل نظر وایي.').join(' '), 21, 39),
          say('spk:0', List.filled(7, 'لومړی ویاند بیا خبرې کوي.').join(' '), 41, 59),
        ]),
        const []));
    expect({for (final l in lines) if (l.text.contains('دوهم')) l.speaker}, {2});
    expect({for (final l in lines) if (l.text.contains('لومړی')) l.speaker}, {1});
  });

  group('Arabic', () {
    final arabic = Arabic.of(quran);
    String write(String t) => arabic.write(t.split(' ')).join(' ');

    test('the opening of a sermon and prayers get Arabic letters', () {
      expect(write('الحمد لله وحده والصلا والسلام علی من لا نبی بعده'), 'الحمد لله وحده والصلاة والسلام على من لا نبي بعده');
      expect(write('بسم الله الرحمن الرحیم'), 'بِسْمِ اللَّهِ الرَّحْمَـٰنِ الرَّحِيمِ');
      expect(write('نحمده و نصلی علی رسوله الکریم اما بعد'), 'نحمده ونصلي على رسوله الكريم أما بعد');
    });

    test('Arabic words in Afghan sentences stay as they are written here', () {
      for (final t in const [
        'محترمو اوریدونکو السلام علیکم ورحمت الله وبرکاته نن موږ تاسو ته خبرونه لرو',
        'رسول الله صلی الله علیه وسلم فرمایي چې علم زده کړئ',
        'ان شاء الله سبا ته به باران وي',
        'وزارت امر بالمعروف و نهی عن المنکر و سمع شکایات اعلامیه داد',
      ]) {
        expect(write(t), t);
      }
      expect(arabic.write(const ['یو', 'دوه']), const ['یو', 'دوه']);
    });
  });

  group('places of words', () {
    test('words that stay keep their place, new ones share the time between', () {
      final was = 'زه نن کورته ځم'.split(' ');
      final t = retime(was, const [0, 100, 200, 400], 'زه نن کور ته ځم'.split(' '), end: 500);
      expect(t.first, 0);
      expect(t[1], 100);
      expect(t.last, 400);
      expect(t[2], inInclusiveRange(100, 400));
      expect(t[3], inInclusiveRange(t[2], 400));
      expect(retime(was, const [0, 100, 200, 400], was, end: 500), const [0, 100, 200, 400]);
      expect(retime(const [], const [], const ['یو'], end: 9), const [9]);
    });
  });
}
