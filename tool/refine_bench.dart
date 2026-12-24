// Compares correction-pass variants on lines saved by caption_probe
// (DUMP_DIR): the streaming text beside what each model writes, from the
// audio alone and from the audio with the streaming text as a draft.
//
//   GEMINI_API_KEY=... dart run tool/refine_bench.dart DIR model1,model2 [batch]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:tv_system/captions/engines/gemini_request.dart';
import 'package:tv_system/captions/engines/model_router.dart';
import 'package:tv_system/captions/text_fix.dart';

Future<void> main(List<String> args) async {
  final key = Platform.environment['GEMINI_API_KEY'] ?? '';
  final dir = Directory(args[0]);
  final models = args[1].split(',');
  final batch = args.length > 2 ? int.parse(args[2]) : 3;
  final variants = (Platform.environment['VARIANTS'] ?? 'audio,draft').split(',');
  final names = dir.listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith('.raw')).toList()..sort();
  final lines = [
    for (final p in names)
      (
        name: p.split('/').last.replaceAll('.raw', ''),
        pcm: Int16List.sublistView(File(p).readAsBytesSync()),
        live: File(p.replaceAll('.raw', '.txt')).readAsStringSync(),
      ),
  ];
  final out = <String, Map<String, String>>{};
  for (final model in models) {
    final info = builtInModels.firstWhere((m) => m.name == model, orElse: () => ModelInfo(model, ModelUse.clip, 1));
    for (final v in variants) {
      for (var i = 0; i < lines.length; i += batch) {
        final group = lines.sublist(i, i + batch > lines.length ? lines.length : i + batch);
        final body = transcribeRequest(
          info,
          [for (final l in group) l.pcm],
          const TranscribeHints(channel: 'د شریعت غږ راډیو', languages: ['Pashto', 'Dari (Afghan Persian)']),
          drafts: v.startsWith('draft') ? [for (final l in group) l.live] : null,
          draftRulesText: v == 'draft2' ? File(Platform.environment['DRAFT2']!).readAsStringSync() : null,
        );
        final t0 = DateTime.now();
        List<String>? texts;
        String err = '';
        for (var attempt = 0; attempt < 3 && texts == null; attempt++) {
          try {
            final res = await http
                .post(Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model:generateContent'),
                    headers: {'content-type': 'application/json', 'x-goog-api-key': key}, body: jsonEncode(body))
                .timeout(const Duration(seconds: 90));
            if (res.statusCode == 200) {
              texts = transcriptsOf(res.body, group.length);
              if (texts == null) err = 'unreadable: ${res.body.length > 200 ? res.body.substring(0, 200) : res.body}';
            } else {
              err = 'HTTP ${res.statusCode} ${res.body.length > 160 ? res.body.substring(0, 160) : res.body}';
              if (res.statusCode == 503) await Future<void>.delayed(const Duration(seconds: 5));
              if (res.statusCode == 429 || res.statusCode == 404 || res.statusCode == 400) break;
            }
          } catch (e) {
            err = '$e';
          }
        }
        final ms = DateTime.now().difference(t0).inMilliseconds;
        stderr.writeln('$model/$v ${group.first.name}.. ${texts == null ? 'ERR $err' : 'ok'} ${ms}ms');
        for (var j = 0; j < group.length; j++) {
          out.putIfAbsent(group[j].name, () => {})['$model/$v'] = texts == null ? '— ($err)' : fixAfghanScript(texts[j]);
        }
      }
    }
  }
  for (final l in lines) {
    stdout.writeln('\n### ${l.name} (${(l.pcm.length / 16000).toStringAsFixed(1)} s)');
    stdout.writeln('  live : ${l.live}');
    for (final e in (out[l.name] ?? const <String, String>{}).entries) {
      final sim = similarity(l.live, e.value);
      stdout.writeln('  ${e.key.padRight(44)} [${sim.toStringAsFixed(2)}] ${e.value}');
    }
  }
}
