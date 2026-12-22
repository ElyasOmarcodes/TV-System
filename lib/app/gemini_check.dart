import 'dart:convert';

import 'package:http/http.dart' as http;

import '../captions/engines/engine.dart';

/// The result of checking a Gemini API key.
class KeyCheck {
  const KeyCheck({required this.ok, required this.message, this.models = const {}});

  final bool ok;

  /// Pashto, one or two lines.
  final String message;

  /// Model id → available.
  final Map<String, bool> models;
}

/// Lists the models the key can use and checks that the two caption
/// models are among them.
Future<KeyCheck> checkGeminiKey(String key, List<String> wanted, {http.Client? client}) async {
  final k = key.trim();
  if (k.isEmpty) return const KeyCheck(ok: false, message: 'کیلي خالي ده.');
  final c = client ?? http.Client();
  try {
    final names = <String>{};
    String? page;
    for (var i = 0; i < 5; i++) {
      final res = await c
          .get(Uri.https('generativelanguage.googleapis.com', '/v1beta/models', {
            'pageSize': '1000',
            'pageToken': ?page,
          }), headers: {'x-goog-api-key': k})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        var msg = res.body;
        try {
          msg = '${((jsonDecode(res.body) as Map<String, dynamic>)['error'] as Map<String, dynamic>)['message']}';
        } catch (_) {}
        return KeyCheck(ok: false, message: explainGeminiError(msg, httpStatus: res.statusCode));
      }
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      for (final m in (j['models'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        names.add((m['name'] as String).replaceFirst('models/', ''));
      }
      page = j['nextPageToken'] as String?;
      if (page == null || page.isEmpty) break;
    }
    final models = {for (final w in wanted) w: names.contains(w)};
    final missing = models.entries.where((e) => !e.value).map((e) => e.key).toList();
    return KeyCheck(
      ok: true,
      message: missing.isEmpty
          ? 'کیلي سمه ده. دواړه ماډلونه شته — ژوندی متن چلېدای شي.'
          : 'کیلي سمه ده، خو دا ماډل یې په لېست کې نشته: ${missing.join('، ')}',
      models: models,
    );
  } catch (e) {
    return KeyCheck(ok: false, message: 'Google ته ونه رسېدو (انټرنېټ؟): $e');
  } finally {
    if (client == null) c.close();
  }
}
