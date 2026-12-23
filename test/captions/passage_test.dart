import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/assembler.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/passage.dart';
import 'package:tv_system/captions/transcript_md.dart';
import 'package:tv_system/captions/types.dart';

void main() {
  const s = kSampleRate;
  PassageLine line(int id, String text, int from, int to) => PassageLine(id: id, text: text, from: from * s, to: to * s);

  http.Response answer(Map<String, Object?> j) => http.Response(
      jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode(j)},
              ],
            },
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'});

  Map<String, Object?> l(int n, String text, {String kind = 'speech', int speaker = 1}) =>
      {'n': n, 'text': text, 'kind': kind, 'speaker': speaker};

  late List<Map<String, dynamic>> sent;
  late DateTime now;
  PassageChecker checker(List<http.Response> answers, List<(List<CheckedLine>?, String?)> got) {
    sent = [];
    now = DateTime(2026, 12, 23, 6);
    final router = ModelRouter(
        apiKey: 'k', clock: () => now, models: const [ModelInfo('a', ModelUse.clip, 1), ModelInfo('b', ModelUse.clip, 2)]);
    return PassageChecker(
      router: router,
      audio: (a, b) => Int16List(b - a),
      clock: () => now,
      client: MockClient((r) async {
        sent.add(jsonDecode(r.body) as Map<String, dynamic>);
        return answers.removeAt(0);
      }),
      onResult: (lines, checked, model) => got.add((checked, model)),
    );
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));
  String asked(int i) => jsonEncode(sent[i]['contents']);

  test('many lines go in one request, with speakers and manner', () async {
    final got = <(List<CheckedLine>?, String?)>[];
    final c = checker([
      answer({
        'subject': 'د افک کیسه',
        'names': ['حمنه بنت جحش'],
        'lines': [
          l(1, 'عایشه رضي الله عنها له خپل برائت خوشاله وه'),
          l(2, 'سمه ده؟'),
          l(2, 'هو، سمه ده', speaker: 2),
          l(3, 'زما خوږه وطنه', kind: 'nasheed', speaker: 0),
          l(4, '', kind: 'music', speaker: 0),
        ],
        'speakers': [
          {'n': 1, 'who': 'کوربه'},
          {'n': 2, 'who': 'مېلمه'},
        ],
      }),
      answer({
        'subject': 'د افک کیسه',
        'names': <String>[],
        'lines': [l(1, 'بیا یې وویل چې راشئ', speaker: 2)],
        'speakers': <Object?>[],
      }),
    ], got);
    c
      ..add(line(1, 'عایشه رضي الله عنها له خپل هرات خوشاله وه', 0, 8))
      ..add(line(2, 'سمه ده هو سمه ده', 8, 14))
      ..add(line(3, 'زما خوږه وطنه کله', 14, 20))
      ..add(line(4, 'ان', 20, 24));
    expect(sent, isEmpty, reason: 'waits for more');
    c.add(line(5, 'او بیا', 24, 30));
    await settle();
    expect(sent, hasLength(1));
    final lines = got.single.$1!;
    expect(lines.map((x) => x.id), [1, 2, 2, 3, 4, 5]);
    expect(lines[0].text, contains('برائت'));
    expect(lines[0].who, 'کوربه');
    expect(lines[2].speaker, 2);
    expect(lines[3].manner, Manner.nasheed);
    expect(lines[3].speaker, isNull);
    expect(lines[4].text, isEmpty);

    // The next request knows the subject, the names, the voices.
    c.add(line(6, 'بیا یې وویل چې راشي', 31, 62));
    await settle();
    expect(asked(1), allOf(contains('د افک کیسه'), contains('حمنه بنت جحش'), contains('The voice of speaker 1 (کوربه)')));
    expect(got.last.$1!.single.speaker, 2);
  });

  test('a cut or foreign answer goes to the next model, then the lines stay', () async {
    final got = <(List<CheckedLine>?, String?)>[];
    final bad = {
      'subject': '',
      'names': <String>[],
      'lines': [l(1, 'هو')],
      'speakers': <Object?>[],
    };
    final c = checker([answer(bad), answer(bad)], got);
    c.add(line(1, 'دا یوه اوږده جمله ده چې ډېر ټکي لري او باید پاتې شي', 0, 30));
    for (var i = 0; i < 4; i++) {
      await settle();
      now = now.add(const Duration(seconds: 1));
      c.tick();
    }
    expect(sent, hasLength(2));
    expect(got.single.$1, isNull);
  });

  test('without any free model the lines do not wait for ever', () async {
    final got = <(List<CheckedLine>?, String?)>[];
    final c = checker([], got);
    for (final m in ['a', 'b']) {
      c.router.failed(m, const ModelFailure(RestReason.perDay));
    }
    c.add(line(1, 'یوه جمله', 0, 30));
    now = now.add(const Duration(seconds: 110));
    c.tick();
    expect(got.single.$1, isNull);
  });

  test('when the free requests of the day are used up, the text is finished at once', () async {
    final got = <(List<CheckedLine>?, String?)>[];
    final c = checker([], got);
    for (final m in ['a', 'b']) {
      c.router.failed(m, const ModelFailure(RestReason.perDay));
    }
    c.add(line(1, 'لومړۍ خبره', 0, 3));
    expect(got, [(null, null)]);
    expect(sent, isEmpty);
    expect(c.pending, 0);
  });

  test('the assembler splits, drops and marks lines, and writes in order', () {
    final written = <CaptionLine>[];
    var t = DateTime(2026, 12, 23, 6, 17);
    final a = CaptionAssembler(refine: true, onLine: written.add, clock: () => t);
    void say(String x, int id, int from, int to) {
      a.addFinal(x, segment: id, from: from * s, to: to * s);
      t = t.add(const Duration(seconds: 5));
      a.tick();
    }

    say('لومړۍ جمله', 0, 0, 4);
    say('پوښتنه او ځواب', 1, 4, 10);
    say('کله چې', 2, 10, 12);
    expect(a.lines, hasLength(3));
    a.settle(1, [(text: 'پوښتنه؟', manner: Manner.talk, speaker: 1, who: null), (text: 'ځواب.', manner: Manner.talk, speaker: 2, who: 'مېلمه')]);
    a.settle(2, const []);
    expect(written, isEmpty, reason: 'the first line is still checked');
    a.settle(0, [(text: 'لومړۍ جمله.', manner: Manner.talk, speaker: 1, who: 'کوربه')]);
    expect(written.map((l) => l.text), ['لومړۍ جمله.', 'پوښتنه؟', 'ځواب.']);
    expect(a.lines.map((l) => l.speaker), [1, 1, 2]);
    expect(a.lines[2].from, greaterThan(a.lines[1].from!));
  });

  test('a full stop at the start belongs to the line before', () {
    final a = CaptionAssembler();
    a.addFinal('الله وايي د عامو مکذبینو');
    a.addFinal('. دا سړی څوک دی');
    expect(a.lines.single.text, 'الله وايي د عامو مکذبینو.');
    expect(a.open, 'دا سړی څوک دی');
    a.addFinal('؟ بل څوک');
    expect(a.openText, isNot(startsWith('؟')));
  });

  test('a sentence heard twice, a little differently, is written once', () {
    final a = CaptionAssembler();
    a.addFinal('نبي کریم صلی الله علیه وسلم عمر رضي الله عنه ته وفرمایل');
    a.addFinal('نبي کریم صلی الله علېه وسلم عمر رضی الله عنه ته وفرمایل چې پرېږده');
    expect('${a.lines.map((l) => l.text).join(' ')} ${a.open}'.split('وفرمایل'), hasLength(2));
  });

  test('Markdown keeps talk, nasheed and recitation apart', () {
    var n = 0;
    CaptionLine c(String text, {Manner m = Manner.talk, int? sp, String? who, String? place, LineKind kind = LineKind.speech}) =>
        CaptionLine(id: n, text: text, at: DateTime(2026, 12, 23, 6, 17, n++ * 4), manner: m, speaker: sp, who: who, place: place, kind: kind);
    final md = MarkdownScript.document('شریعت غږ', [
      c('سلام.', sp: 1, who: 'کوربه'),
      c('ښه راغلاست.', sp: 1, who: 'کوربه'),
      c('مننه.', sp: 2),
      c('♪ موسیقي', kind: LineKind.music),
      c('زما وطنه', m: Manner.nasheed),
      c('♪ موسیقي', kind: LineKind.music),
      c('خوږ وطنه', m: Manner.nasheed),
      c('﴿فَبِأَيِّ﴾', m: Manner.quran, place: 'الرحمن 36'),
    ]);
    expect(md, contains('**🎙 ویاند ۱ — کوربه** · 06:17:00\n\nسلام. ښه راغلاست.'));
    expect(md, contains('**🎙 ویاند ۲** · 06:17:08\n\nمننه.'));
    expect(md, contains('> **♫ نشید** · 06:17:16\n>\n> زما وطنه  \n> خوږ وطنه'));
    expect(md, contains('> **۞ تلاوت** · 06:17:28\n>\n> ﴿فَبِأَيِّ﴾ — *الرحمن 36*'));
    expect(md, isNot(contains('موسیقي')));

    // One verse, said with pauses, is written as one.
    final verse = MarkdownScript.document('x', [
      c('﴿وَرْدَةً كَالدِّهَانِ﴾', m: Manner.quran, place: 'الرحمن 37'),
      c('﴿فَبِأَيِّ آلَاءِ﴾', m: Manner.quran, place: 'الرحمن 38'),
      c('﴿رَبِّكُمَا تُكَذِّبَانِ﴾', m: Manner.quran, place: 'الرحمن 38–39'),
      c('﴿الم﴾', m: Manner.quran, place: 'البقرة 1'),
      c('دا آیت.', sp: 1),
    ]);
    expect(verse, contains('> ﴿وَرْدَةً كَالدِّهَانِ فَبِأَيِّ آلَاءِ رَبِّكُمَا تُكَذِّبَانِ﴾ ﴿الم﴾ — *الرحمن 37–39، البقرة 1*'));
    expect(verse, contains('دا آیت.'));
  });
}
