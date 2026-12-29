import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../captions/engines/sammaa_server.dart';

/// The languages of the model, as people call them.
const teachLangs = {'ps': 'پښتو', 'fa': 'دري / فارسي', 'ar': 'عربي', 'en': 'انګلیسي'};

/// Something the class did not do, in words for the person.
class ClassError implements Exception {
  const ClassError(this.message, {this.status = 0});
  final String message;

  /// What the server said; 0: it was not reached, trying again may help.
  final int status;

  bool get unreached => status == 0 || status >= 500;

  @override
  String toString() => message;
}

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
Map<String, dynamic> _m(Object? v) => (v as Map?)?.cast<String, dynamic>() ?? const {};
Map<String, double> _ds(Object? v) => {for (final e in _m(v).entries) e.key: _d(e.value)};
DateTime? _t(Object? v) => _i(v) == 0 ? null : DateTime.fromMillisecondsSinceEpoch(_i(v) * 1000);

/// How many clips, how long, and in what condition.
class Told {
  Told(Map<String, dynamic> j)
      : clips = _i(j['clips']),
        hours = _d(j['hours']),
        langs = _ds(j['langs']),
        kinds = _ds(j['kinds']),
        clean = _i(j['clean']),
        noisy = _i(j['noisy']),
        same = _i(j['same']),
        change = _d(j['change']);

  final int clips;
  final double hours;

  /// Hours by language and by where the sound came from (`mic`, `file`,
  /// `radio`).
  final Map<String, double> langs;
  final Map<String, double> kinds;

  /// Clips from a quiet place, and with much noise.
  final int clean;
  final int noisy;

  /// Clips whose text was sent as the model had written it.
  final int same;

  /// How much of the model's text was changed, in percent.
  final double change;
}

/// Who asks, and what they have done.
class Me {
  Me(Map<String, dynamic> j)
      : isOwner = j['role'] == 'owner',
        name = '${j['name']}',
        owner = '${j['owner']}',
        open = Told(_m(j['open'])),
        waiting = Told(_m(j['waiting'])),
        yes = Told(_m(j['yes'])),
        no = Told(_m(j['no'])),
        today = _d(j['today']),
        radio = j['radio'] == true,
        toJudge = _i(j['waiting_for_me']);

  final bool isOwner;
  final String name;
  final String owner;

  /// Clips to be corrected, sent, accepted and refused.
  final Told open;
  final Told waiting;
  final Told yes;
  final Told no;
  final double today;

  /// There are pieces of radio to correct.
  final bool radio;
  final int toJudge;
}

/// A few seconds of sound and its text.
class Piece {
  Piece(Map<String, dynamic> j)
      : id = '${j['id']}',
        who = '${j['who']}',
        name = '${j['name'] ?? ''}',
        state = '${j['state']}',
        seconds = _d(j['seconds']),
        lang = '${j['lang']}',
        draft = '${j['draft'] ?? ''}',
        text = j['text'] as String?,
        kind = '${j['kind']}',
        title = '${j['title'] ?? ''}',
        note = j['note'] as String?,
        db = _i(j['db']),
        change = _d(j['change']),
        learnt = j['order'] != null;

  final String id;
  final String who;
  final String name;

  /// `open`, `waiting`, `yes` or `no`.
  final String state;
  final double seconds;
  final String lang;

  /// What the model wrote, and what a person made of it.
  final String draft;
  final String? text;
  final String kind;
  final String title;
  final String? note;

  /// How far the voice stands above the noise.
  final int db;
  final double change;

  /// It is in a training already.
  final bool learnt;

  String get source => kind == 'radio' ? 'راډیو' : (kind == 'mic' ? 'ثبت شوی غږ' : 'فایل');
}

class Person {
  Person(Map<String, dynamic> j)
      : id = '${j['id']}',
        name = '${j['name']}',
        on = j['on'] != false,
        last = _t(j['last']),
        invite = j['invite'] as String?,
        waiting = Told(_m(j['waiting'])),
        yes = Told(_m(j['yes'])),
        no = Told(_m(j['no']));

  final String id;
  final String name;
  final bool on;
  final DateTime? last;

  /// What they type to come in; null for the owner.
  final String? invite;
  final Told waiting;
  final Told yes;
  final Told no;

  double get hours => waiting.hours + yes.hours + no.hours;
}

/// The accepted work of some people, on its way through one training.
class Order {
  Order(Map<String, dynamic> j)
      : id = '${j['id']}',
        state = '${j['state']}',
        made = _t(j['made']) ?? DateTime.now(),
        hours = _d(j['hours']),
        clips = _i(j['fresh']),
        people = [for (final p in j['people'] as List? ?? const []) '$p'],
        started = _t(j['started']),
        ended = _t(j['ended']),
        better = j['better'] == true,
        before = _ds(j['before']),
        after = _ds(j['after']);

  final String id;

  /// `ready`, `training`, `stopped` or `done`.
  final String state;
  final DateTime made;
  final double hours;
  final int clips;
  final List<String> people;
  final DateTime? started;
  final DateTime? ended;
  final bool better;

  /// Wrong words in a hundred, by language.
  final Map<String, double> before;
  final Map<String, double> after;
}

class Training {
  Training(Map<String, dynamic> j)
      : goal = _d(j['goal']),
        fresh = Told(_m(j['fresh'])),
        learnt = _d(j['learnt']),
        waiting = _i(j['waiting']),
        people = [
          for (final p in (j['people'] as List? ?? const []).cast<Map<String, dynamic>>())
            (id: '${p['id']}', name: '${p['name']}', told: Told(p)),
        ],
        orders = [for (final o in (j['orders'] as List? ?? const []).cast<Map<String, dynamic>>()) Order(o)],
        busy = j['busy'] == null ? null : '${_m(j['busy'])['machine']}'.toUpperCase();

  /// New hours that are worth one training.
  final double goal;

  /// Accepted, and in no training yet.
  final Told fresh;
  final double learnt;
  final int waiting;
  final List<({String id, String name, Told told})> people;

  /// Newest first.
  final List<Order> orders;

  /// The machine that trains the model now.
  final String? busy;

  Order? get running => orders.isEmpty || !const {'ready', 'training', 'stopped'}.contains(orders.first.state) ? null : orders.first;
}

/// How far the server is with a sound that was sent.
class SoundState {
  SoundState(Map<String, dynamic> j)
      : state = '${j['state']}',
        got = _i(j['got']),
        done = _d(j['done']),
        clips = _i(j['clips']),
        error = j['error'] as String?;

  /// `coming`, `waiting`, `working`, `done` or `failed`.
  final String state;
  final int got;
  final double done;
  final int clips;
  final String? error;
}

/// The class on Hugging Face (`asr/ghag/classroom.py`). [key] opens it: the
/// code of somebody who was invited, or the token of its owner.
class ClassRoom {
  ClassRoom(String address, this.key, {http.Client? client})
      : base = Uri.parse(address),
        _client = client ?? http.Client();

  final Uri base;
  final String key;
  final http.Client _client;

  /// Bytes sent at once: a weak line loses only this much.
  static const part = 512 * 1024;

  Map<String, String> get _headers => {'x-key': key};

  Future<http.Response> _ask(String how, String path, {Map<String, String>? query, Object? body, Duration patience = const Duration(seconds: 40)}) async {
    final url = base.replace(path: path, queryParameters: query);
    final r = http.Request(how, url)..headers.addAll(_headers);
    if (body is Uint8List) {
      r.bodyBytes = body;
    } else if (body != null) {
      r
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    final http.Response got;
    try {
      got = await http.Response.fromStream(await _client.send(r)).timeout(patience);
    } on TimeoutException {
      throw await _why('سرور ځواب ورنه کړ. بیا هڅه وکړئ.');
    } catch (_) {
      throw const ClassError('سرور ته ونه رسېدو. انټرنېټ مو وګورئ.');
    }
    if (got.statusCode == 200) return got;
    String? said;
    try {
      said = (jsonDecode(utf8.decode(got.bodyBytes)) as Map)['error'] as String?;
    } catch (_) {} // not from our own server: the page of a Space that sleeps
    if (said != null) throw ClassError(said, status: got.statusCode);
    throw await _why('سرور ستونزه لري (${got.statusCode}).');
  }

  Future<ClassError> _why(String or) async =>
      ClassError((await SammaaServer.trouble(_client, base, key.startsWith('hf_') ? key : '', or)).message);

  Future<Map<String, dynamic>> _json(String how, String path, {Map<String, String>? query, Object? body, Duration? patience}) async {
    final r = await _ask(how, path, query: query, body: body, patience: patience ?? const Duration(seconds: 40));
    try {
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw const ClassError('په دې پته کې د سمّاع ښوونځی نشته.', status: 404);
    }
  }

  Future<Me> me() async => Me(await _json('GET', '/me'));

  // One's own work.
  Future<String> newSound(String name, int size, {bool mic = false, List<String> langs = const []}) async =>
      '${(await _json('POST', '/sound', body: {'name': name, 'size': size, 'langs': langs, 'from': mic ? 'mic' : 'file'}))['id']}';

  Future<SoundState> putSound(String id, int at, Uint8List bytes) async => SoundState(
      await _json('PUT', '/sound/$id', query: {'at': '$at'}, body: bytes, patience: const Duration(seconds: 120)));

  Future<SoundState> soundState(String id) async => SoundState(await _json('GET', '/sound/$id'));

  Future<int> moreRadio(int n, {String? lang}) async =>
      _i((await _json('POST', '/radio', body: {'n': n, 'lang': lang}, patience: const Duration(seconds: 90)))['clips']);

  Future<({List<Piece> clips, int of})> clips(List<String> states, {String? who, int first = 0, int n = 50}) async {
    final j = await _json('GET', '/clips', query: {'state': states.join(','), 'who': ?who, 'first': '$first', 'n': '$n'});
    return (clips: [for (final c in (j['clips'] as List).cast<Map<String, dynamic>>()) Piece(c)], of: _i(j['of']));
  }

  /// The sound of a clip, as a FLAC file.
  Future<Uint8List> hear(String id) async => (await _ask('GET', '/clip/$id/sound')).bodyBytes;

  Future<Piece> write(String id, String text, String lang) async => Piece(await _json('POST', '/clip/$id', body: {'text': text, 'lang': lang}));

  Future<void> leaveOut(String id) => _ask('DELETE', '/clip/$id');

  // The owner's.
  Future<int> judge({List<String> ids = const [], String? who, required bool yes, String note = ''}) async =>
      _i((await _json('POST', '/judge', body: {'ids': ids, 'who': who, 'yes': yes, 'note': note}))['clips']);

  Future<List<Person>> people() async =>
      [for (final p in ((await _json('GET', '/people'))['people'] as List).cast<Map<String, dynamic>>()) Person(p)];

  Future<({String id, String invite})> addPerson(String name) async {
    final j = await _json('POST', '/people', body: {'name': name});
    return (id: '${j['id']}', invite: '${j['invite']}');
  }

  Future<String> changePerson(String id, {bool? on, bool newCode = false}) async =>
      '${(await _json('POST', '/people/$id', body: {'on': on, 'new_code': newCode}))['invite']}';

  Future<void> forgetPerson(String id) => _ask('DELETE', '/people/$id');

  Future<Training> training() async => Training(await _json('GET', '/training'));

  Future<void> order(List<String> who) => _ask('POST', '/training', body: {'who': who});

  Future<void> cancelOrder() => _ask('DELETE', '/training');
}

/// Reads an invitation, `SPACE.ABCDE-FGHJK`, also out of the message it came in.
({String server, String code})? readInvite(String typed) {
  final m = RegExp(r'([a-z0-9][a-z0-9-]*)\s*\.\s*([a-z0-9]{5})\s*-\s*([a-z0-9]{5})(?![a-z0-9])', caseSensitive: false).firstMatch(typed);
  return m == null ? null : (server: 'https://${m[1]!.toLowerCase()}.hf.space', code: '${m[2]}-${m[3]}'.toUpperCase());
}
