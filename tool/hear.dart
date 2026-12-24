// Hears a recording the way the app hears a channel, without waiting for
// real time: both ears, voices, telephone, songs, the Quran.
//
//   GEMINI_API_KEY=… dart run tool/hear.dart rec.raw [--langs ps+fa]
//       [--from S] [--to S] [--lead 30] [--first finals.json] [--first-only]
//       [--cache DIR] [--file | --md]
//
// Prints the lines as they stand on the page at the end; with --file those
// of the text file, with --md the Markdown file.
//
// rec.raw is 16 kHz mono s16. With --first, the first ear's text is read
// from the file, or made (through Gemini Live, at 3.5 times real time) and
// saved there. Answers are kept in --cache, so a second run costs nothing.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tv_system/captions/assembler.dart';
import 'package:tv_system/captions/dsp/analyzer.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/engines/gemini_live.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/engines/second_ear.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/quran.dart';
import 'package:tv_system/captions/recent_audio.dart';
import 'package:tv_system/captions/scribe.dart';
import 'package:tv_system/captions/spelling.dart';
import 'package:tv_system/captions/transcript_md.dart';
import 'package:tv_system/captions/types.dart';

Future<void> main(List<String> argv) async {
  final args = [...argv];
  String? option(String name) {
    final i = args.indexOf(name);
    if (i < 0) return null;
    final v = args[i + 1];
    args.removeRange(i, i + 2);
    return v;
  }

  final md = args.remove('--md'), quiet = args.remove('--quiet'), firstOnly = args.remove('--first-only');
  final file = args.remove('--file');
  final langs = (option('--langs') ?? 'ps+fa').split('+');
  final lead = double.parse(option('--lead') ?? '30');
  final from = double.parse(option('--from') ?? '0'), to = double.parse(option('--to') ?? '1e9');
  final first = option('--first');
  final cache = Directory(option('--cache') ?? '${Directory.systemTemp.path}/hear')..createSync(recursive: true);
  final key = Platform.environment['GEMINI_API_KEY'] ?? '';
  final bytes = File(args.single).readAsBytesSync();
  var pcm = Int16List.sublistView(bytes, 0, bytes.length & ~1);
  pcm = Int16List.sublistView(pcm, (from * kSampleRate).round().clamp(0, pcm.length), (to * kSampleRate).clamp(0, pcm.length).round());

  final target = CaptionTarget(id: 'x', name: args.single.split('/').last, urls: const [''], langs: langs, isRadio: true);
  PashtoSpeller.shared = PashtoSpeller.parse(File('assets/ps_lexicon.bin').readAsBytesSync());
  Quran.shared = Quran.parse(File('assets/quran.txt').readAsStringSync());
  final analyzer = AudioAnalyzer();
  final blocks = [
    for (var i = 0; (i + 1) * kBlockSamples <= pcm.length; i++)
      () {
        final p = Int16List.sublistView(pcm, i * kBlockSamples, (i + 1) * kBlockSamples);
        return AudioBlock(pcm: p, startSample: i * kBlockSamples, info: analyzer.analyze(p));
      }(),
  ];

  // The first ear.
  var finals = <Map<String, dynamic>>[];
  if (first != null) {
    if (File(first).existsSync()) {
      finals = (jsonDecode(File(first).readAsStringSync()) as List).cast<Map<String, dynamic>>();
    } else {
      finals = await _live(key, target, blocks);
      File(first).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(finals));
    }
  }

  if (firstOnly) exit(0);

  // The second.
  var sent = 0;
  final real = http.Client();
  final client = MockClient((r) async {
    final f = File('${cache.path}/${keyHash(r.body)}_${r.body.length}.json');
    if (f.existsSync()) return http.Response.bytes(f.readAsBytesSync(), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    sent++;
    final res = await real.post(r.url, headers: {'content-type': 'application/json', 'x-goog-api-key': key}, body: r.body);
    if (res.statusCode == 200) f.writeAsBytesSync(res.bodyBytes);
    await Future<void>.delayed(const Duration(milliseconds: 2100)); // (30 requests a minute)
    return res;
  });
  var clock = DateTime(2026, 12, 23, 7, 30);
  final begin = clock;
  final recent = RecentAudio();
  final speller = PashtoSpeller.shared!;
  final scribe = Scribe(recent, spell: speller.fix, quran: () => Quran.shared);
  final written = <CaptionLine>[];
  final captions = CaptionAssembler(onLine: written.add, refine: true, clock: () => clock, maxLines: 100000)
    ..byTime = true
    ..clockAt = ((s) => begin.add(Duration(milliseconds: s * 1000 ~/ kSampleRate)));
  final passages = <String>[];
  late final SecondEar ear;
  ear = SecondEar(
    router: ModelRouter(apiKey: key.isEmpty ? 'none' : key, clock: () => clock),
    recent: recent,
    clock: () => clock,
    client: client,
    languageCodes: liveLanguageCodes(langs),
    first: (a, b) => [
      for (final l in captions.lines)
        if (l.kind == LineKind.speech && l.state != TextState.verified && l.to! > a && l.from! < b) (text: l.text, from: l.from!, to: l.to!),
    ],
    onHeard: (h) {
      passages.add('${(h.from / kSampleRate + from).toStringAsFixed(1)}–${(h.sure / kSampleRate + from).toStringAsFixed(1)}(${((h.to - h.sure) / kSampleRate).toStringAsFixed(1)})');
      captions.replace(h.from, h.to, scribe.write(h, [
        for (final l in captions.lines)
          if (l.kind == LineKind.speech && l.to! > h.from && l.from! < h.to) l,
      ]), sure: h.doubt ?? h.sure);
      for (final (a, b) in scribe.joined) {
        captions.sameSpeaker(a, b);
      }
      for (final n in scribe.callers) {
        captions.overPhone(n, 0);
      }
    },
    onMissed: (a, b) {
      stdout.writeln('missed ${a / kSampleRate}–${b / kSampleRate}');
      captions.release(b);
    },
  )..log = (s) => quiet ? null : stderr.writeln('  · $s');
  var n = 0;
  for (final b in blocks) {
    recent.add(b);
    clock = clock.add(kBlockDuration);
    while (n < finals.length && (finals[n]['to'] as int) + kSampleRate <= b.endSample) {
      final f = finals[n++];
      captions.addFinal(speller.fix(f['text'] as String), lang: f['lang'] as String?, from: f['from'] as int, to: f['to'] as int);
    }
    ear.tick(heard: b.endSample - (lead * kSampleRate).round());
    while (ear.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }
  captions
    ..flush()
    ..keepAll();
  ear.stop();
  if (md) {
    stdout.write(MarkdownScript.document(target.name, written));
  } else {
    for (final l in file ? written : captions.lines) {
      final f = l.from == null ? 0.0 : l.from! / kSampleRate + from, t = l.to == null ? 0.0 : l.to! / kSampleRate + from;
      stdout.writeln('${f.toStringAsFixed(1).padLeft(7)}–${t.toStringAsFixed(1).padLeft(6)} '
          '${l.state == TextState.kept ? '¹' : ' '}${l.phone ? '📞' : ''}${l.kind != LineKind.speech ? '' : l.manner == Manner.talk ? '[${l.speaker ?? '-'}]' : l.manner.name} ${l.text}'
          '${l.place == null ? '' : ' (${l.place})'}');
    }
  }
  stderr.writeln('passages ${passages.join(' ')}\nrequests ${ear.requests} (sent $sent)');
  exit(0);
}

Future<List<Map<String, dynamic>>> _live(String key, CaptionTarget target, List<AudioBlock> blocks) async {
  final engine = buildEngine(target, EngineSettings(apiKey: key)) as GeminiLiveEngine;
  final out = <Map<String, dynamic>>[];
  engine.events.listen((e) {
    if (e is FinalText && e.from != null) out.add({'text': e.text, 'lang': e.lang, 'from': e.from, 'to': e.to});
    if (e is EngineStatus && e.message != null) stderr.writeln('first ear: ${e.message}');
  });
  await engine.start();
  for (final b in blocks) {
    engine.add(b..releasedAt = DateTime.now());
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  await Future<void>.delayed(const Duration(seconds: 6));
  await engine.stop();
  return out..sort((a, b) => (a['from'] as int).compareTo(b['from'] as int));
}
