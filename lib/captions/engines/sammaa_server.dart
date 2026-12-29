import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// A word of our model, with its place in the sound that was sent.
class SammaaWord {
  const SammaaWord(this.text, this.start, this.end, [this.sure = 1]);

  final String text;

  /// Seconds.
  final double start;
  final double end;

  /// 0-1.
  final double sure;
}

/// What a server says of itself.
class SammaaAbout {
  const SammaaAbout({required this.model, required this.langs, required this.speed});

  final String model;

  /// The languages it writes ("ps", "fa").
  final List<String> langs;

  /// Seconds of work for one second of sound.
  final double speed;

  /// How many channels it can write at once, with a third in reserve.
  int get channels => speed <= 0 ? 99 : (0.67 / speed).floor();
}

/// The server did not write.
class SammaaError implements Exception {
  const SammaaError(this.message, {this.fatal = false, this.badSound = false});

  /// Pashto, for the user.
  final String message;

  /// Asking again will not help: the address or the token is wrong.
  final bool fatal;

  /// Only this clip was refused.
  final bool badSound;

  @override
  String toString() => message;
}

/// Our own speech model (`asr/space` in this repository), asked over HTTP.
///
/// It runs on the user's private Hugging Face Space, which wants a token of
/// the type "Read". A Space nobody used for two days sleeps; the first
/// request wakes it, and gets its answer a minute or two later.
class SammaaServer {
  SammaaServer(String address, {String token = '', http.Client? client})
      : base = Uri.parse(address.trim()),
        token = token.trim(),
        _client = client ?? http.Client(),
        _owns = client == null;

  final Uri base;
  final String token;
  final http.Client _client;
  final bool _owns;

  Map<String, String> get _headers => {if (token.isNotEmpty) 'authorization': 'Bearer $token'};

  Future<SammaaAbout> about() async {
    final j = await _json(() => _client.get(base.replace(path: '/about'), headers: _headers), const Duration(seconds: 20));
    return SammaaAbout(
      model: '${j['model'] ?? ''}',
      langs: [for (final l in j['langs'] as List? ?? const []) '$l'],
      speed: (j['speed'] as num?)?.toDouble() ?? 0,
    );
  }

  /// The words in [sound] (a FLAC or WAV file of up to a minute). With
  /// [langs], only their letters are written. A long clip is 140 kB: a weak
  /// line of 16 kbit/s needs over a minute for it, and must not begin again and again.
  Future<List<SammaaWord>> caption(Uint8List sound, {List<String> langs = const []}) async {
    final url = base.replace(path: '/caption', queryParameters: langs.isEmpty ? null : {'langs': langs.join(',')});
    final j = await _json(() => _client.post(url, headers: {..._headers, 'content-type': 'audio/flac'}, body: sound), const Duration(seconds: 90));
    return [
      for (final w in (j['words'] as List).cast<List<dynamic>>())
        SammaaWord('${w[0]}', (w[1] as num).toDouble(), (w[2] as num).toDouble(), (w[3] as num).toDouble()),
    ];
  }

  Future<Map<String, dynamic>> _json(Future<http.Response> Function() ask, Duration patience) async {
    final http.Response r;
    try {
      r = await ask().timeout(patience);
    } on TimeoutException {
      throw await _why('سرور ځواب ورنه کړ.');
    } catch (_) {
      throw const SammaaError('سرور ته ونه رسېدو (انټرنېټ؟).');
    }
    if (r.statusCode == 200) {
      try {
        return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      } catch (_) {
        throw const SammaaError('په دې پته کې زموږ موډل نشته.', fatal: true);
      }
    }
    switch (r.statusCode) {
      case 401 || 403 || 404:
        throw const SammaaError('سرور ونه منله: پته یا ټوکن سم نه دی.', fatal: true);
      case 400 || 413 || 422:
        throw SammaaError('سرور دا غږ ونه مانه: ${r.body}', badSound: true);
      default:
        throw await _why('سرور ستونزه لري (${r.statusCode}).');
    }
  }

  Future<SammaaError> _why(String or) => trouble(_client, base, token, or);

  /// Why the Space at [base] does not answer, as Hugging Face says it; else [or].
  static Future<SammaaError> trouble(http.Client client, Uri base, String token, String or) async {
    if (!base.host.endsWith('.hf.space')) return SammaaError(or);
    try {
      final id = (await _hub(client, '/api/spaces/by-subdomain/${base.host.split('.').first}', token))['id'];
      final stage = '${(await _hub(client, '/api/spaces/$id/runtime', token))['stage']}';
      return switch (stage) {
        'SLEEPING' || 'APP_STARTING' || 'RUNNING_APP_STARTING' => const SammaaError('سرور ویده و؛ ویښېږي. یوه یا دوه دقیقې وخت نیسي…'),
        'BUILDING' || 'RUNNING_BUILDING' => const SammaaError('سرور جوړېږي؛ څو دقیقې وخت نیسي…'),
        'PAUSED' || 'STOPPED' => const SammaaError('سرور درول شوی. په Hugging Face کې یې بیا چالان کړئ.'),
        'RUNNING' => SammaaError(or),
        _ => SammaaError('سرور په Hugging Face کې خراب دی ($stage).'),
      };
    } catch (_) {
      return SammaaError(or);
    }
  }

  void close() {
    if (_owns) _client.close();
  }

  /// The address of the server the user means: what they typed (an address,
  /// a page on huggingface.co, or `name/space`), or, when they typed
  /// nothing, the Space [name] of the token's owner.
  static Future<String> find(
    String typed,
    String token, {
    http.Client? client,
    String name = 'sammaa',
    String missing = 'ستاسو په Hugging Face حساب کې د سمّاع سرور لا نشته. لومړی یې د Kaggle په نوټبوک جوړ کړئ.',
  }) async {
    final c = client ?? http.Client();
    try {
      final t = typed.trim();
      var space = RegExp(r'huggingface\.co/spaces/([^/\s]+/[^/\s?#]+)').firstMatch(t)?[1];
      if (space == null) {
        if (t.contains('://')) return Uri.parse(t).origin;
        if (t.isNotEmpty && !t.contains('/')) return 'https://$t';
        space = t;
      }
      final Map<String, dynamic> me;
      if (token.trim().isNotEmpty) {
        me = await _hub(c, '/api/whoami-v2', token);
        // Who has it can change and delete everything of the account.
        if (me case {'auth': {'accessToken': {'role': 'write'}}}) {
          throw const SammaaError('دا د Write ټوکن دی. د خوندیتوب لپاره یوازې د Read ټوکن کاروئ.', fatal: true);
        }
      } else if (space.isEmpty) {
        throw const SammaaError('ټوکن ورکړئ.', fatal: true);
      } else {
        me = const {};
      }
      final own = space.isEmpty;
      if (own) space = '${me['name']}/$name';
      final page = await _hub(c, '/api/spaces/$space', token,
          missing: own ? missing : '«$space» په Hugging Face کې ونه موندل شو.');
      final host = page['host'];
      if (host == null) throw SammaaError('سرور «$space» لا نه دی چمتو. په Hugging Face کې یې پاڼه وګورئ.');
      return '$host';
    } on SammaaError {
      rethrow;
    } catch (_) {
      throw const SammaaError('Hugging Face ته ونه رسېدو (انټرنېټ؟).');
    } finally {
      if (client == null) c.close();
    }
  }

  /// Asks huggingface.co itself.
  static Future<Map<String, dynamic>> _hub(http.Client c, String path, String token, {String missing = 'ونه موندل شو.'}) async {
    final r = await c
        .get(Uri.https('huggingface.co', path), headers: {if (token.trim().isNotEmpty) 'authorization': 'Bearer ${token.trim()}'})
        .timeout(const Duration(seconds: 15));
    return switch (r.statusCode) {
      200 => jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>,
      401 || 403 => throw const SammaaError('ټوکن سم نه دی.', fatal: true),
      404 => throw SammaaError(missing, fatal: true),
      _ => throw SammaaError('Hugging Face ستونزه لري (${r.statusCode}).'),
    };
  }
}
