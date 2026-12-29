import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Hugging Face did not help; in words for the person.
class HubError implements Exception {
  const HubError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The address of the class that belongs to the owner of [token].
Future<String> findClass(String token, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    if (token.trim().isEmpty) throw const HubError('لومړی خپل ټوکن ولیکئ.');
    final me = await _hub(c, '/api/whoami-v2', token);
    // Who has it can change and delete everything of the account.
    if (me case {'auth': {'accessToken': {'role': 'write'}}}) {
      throw const HubError('دا د Write ټوکن دی. د خوندیتوب لپاره یوازې د Read ټوکن کاروئ.');
    }
    final page = await _hub(c, '/api/spaces/${me['name']}/sammaa-class', token,
        missing: 'ستاسو ښوونځی لا نه دی جوړ شوی. په کېګل کې د سمّاع نوټبوک یو ځل وچلوئ.');
    final host = page['host'];
    if (host == null) throw const HubError('ستاسو ښوونځی لا جوړېږي. څو دقیقې وروسته بیا هڅه وکړئ.');
    return '$host';
  } on HubError {
    rethrow;
  } catch (_) {
    throw const HubError('Hugging Face ته ونه رسېدو. انټرنېټ مو وګورئ.');
  } finally {
    if (client == null) c.close();
  }
}

/// Why the server at [base] does not answer, as Hugging Face says it; else [or].
Future<String> whyNot(http.Client client, Uri base, String token, String or) async {
  if (!base.host.endsWith('.hf.space')) return or;
  try {
    final id = (await _hub(client, '/api/spaces/by-subdomain/${base.host.split('.').first}', token))['id'];
    final stage = '${(await _hub(client, '/api/spaces/$id/runtime', token))['stage']}';
    return switch (stage) {
      'SLEEPING' || 'APP_STARTING' || 'RUNNING_APP_STARTING' => 'سرور ویده و؛ ویښېږي. یوه یا دوه دقیقې وخت نیسي…',
      'BUILDING' || 'RUNNING_BUILDING' => 'سرور جوړېږي؛ څو دقیقې وخت نیسي…',
      'PAUSED' || 'STOPPED' => 'سرور درول شوی. په Hugging Face کې یې بیا چالان کړئ.',
      'RUNNING' => or,
      _ => 'سرور په Hugging Face کې خراب دی ($stage).',
    };
  } catch (_) {
    return or;
  }
}

Future<Map<String, dynamic>> _hub(http.Client c, String path, String token, {String missing = 'ونه موندل شو.'}) async {
  final r = await c
      .get(Uri.https('huggingface.co', path), headers: {if (token.trim().isNotEmpty) 'authorization': 'Bearer ${token.trim()}'})
      .timeout(const Duration(seconds: 15));
  return switch (r.statusCode) {
    200 => jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>,
    401 || 403 => throw const HubError('ټوکن سم نه دی.'),
    404 => throw HubError(missing),
    _ => throw HubError('Hugging Face ستونزه لري (${r.statusCode}).'),
  };
}
