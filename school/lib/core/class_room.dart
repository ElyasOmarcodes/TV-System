import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'hub.dart';
import 'mixed.dart';

/// The languages of the model, as people call them.
const languages = {'ps': 'پښتو', 'fa': 'دري / فارسي', 'ar': 'عربي', 'en': 'انګلیسي'};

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
List<double> _days(Object? v) => [for (final d in v as List? ?? const []) _d(d)];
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

/// What the owner may let somebody do: judge the work of others, be believed
/// without a judge, look after people, bring sentences, order the training.
enum Right { judge, trust, people, lines, train }

Set<Right> _rights(Map<String, dynamic> j) => {
      for (final r in Right.values)
        // An older server tells two of them, each by its own name.
        if (((j['rights'] as List?) ?? const []).contains(r.name) || j[r.name] == true) r,
    };

/// Who asks, and what they have done.
class Me {
  Me(Map<String, dynamic> j)
      : isOwner = j['role'] == 'owner',
        id = '${j['id'] ?? (j['role'] == 'owner' ? 'owner' : '')}',
        rights = {..._rights(j), if (j['trusted'] == true) Right.trust},
        name = '${j['name']}',
        owner = '${j['owner']}',
        open = Told(_m(j['open'])),
        waiting = Told(_m(j['waiting'])),
        yes = Told(_m(j['yes'])),
        no = Told(_m(j['no'])),
        today = _d(j['today']),
        radio = j['radio'] == true,
        toJudge = _i(j['waiting_for_me']),
        can = {for (final c in j['can'] as List? ?? const []) '$c'},
        days = _days(j['days']),
        daily = _i(j['daily']) == 0 ? 10 : _i(j['daily']),
        notice = '${j['notice'] ?? ''}',
        lines = _i(j['lines']);

  final bool isOwner;

  /// Empty: a server that does not tell.
  final String id;
  final Set<Right> rights;

  bool may(Right r) => isOwner || rights.contains(r);

  /// They run the school beside the owner.
  bool get leads => may(Right.judge) && may(Right.people) && may(Right.train);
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

  /// What this server can do beyond the beginning; an older one says nothing.
  final Set<String> can;

  /// Minutes sent on each of the last days, today last.
  final List<double> days;

  /// Minutes the owner hopes for in a day.
  final int daily;

  /// A word of the owner to everybody.
  final String notice;

  /// Sentences they have not read aloud yet.
  final int lines;

  double get minutesToday => days.isEmpty ? today * 60 : days.last;

  /// Days in a row on which something was sent. Today may still come.
  int get streak {
    var n = 0;
    for (var i = days.length - 1; i >= 0; i--) {
      if (days[i] > 0) {
        n++;
      } else if (i != days.length - 1) {
        break;
      }
    }
    return n;
  }
}

/// A few seconds of sound and its text.
class Piece {
  Piece(Map<String, dynamic> j)
      : _said = j,
        id = '${j['id']}',
        who = '${j['who']}',
        name = '${j['name'] ?? ''}',
        state = '${j['state']}',
        seconds = _d(j['seconds']),
        lang = '${j['lang']}',
        draft = '${j['draft'] ?? ''}',
        raw = j['text'] as String?,
        text = j['text'] == null ? null : plain('${j['text']}'),
        kind = '${j['kind']}',
        title = '${j['title'] ?? ''}',
        note = j['note'] as String?,
        by = j['by'] as String?,
        busy = '${j['busy'] ?? ''}' == '' ? null : (id: '${j['busy']}', name: '${j['busy_name'] ?? ''}'),
        at = (j['at'] as List?)?.map(_i).toList(),
        db = _i(j['db']),
        change = _d(j['change']),
        sent = _t(j['sent']) ?? _t(j['made']),
        made = _t(j['made']),
        place = _i(j['place']),
        places = _i(j['places']),
        doubt = {for (final i in j['doubt'] as List? ?? const []) _i(i)},
        learnt = j['order'] != null;

  final Map<String, dynamic> _said;

  /// The same piece after the server changed it; an answer to a change does not
  /// tell everything again.
  Piece now(Piece p) => Piece({..._said, ...p._said});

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

  /// [text] with the marks of other languages in it, see `mixed.dart`.
  final String? raw;
  final String kind;
  final String title;
  final String? note;

  /// Who judged it, if it was not the owner.
  final String? by;

  /// Who judges it now.
  final ({String id, String name})? busy;

  /// When each word of [draft] is said, see `Said.of`.
  final List<int>? at;

  /// How far the voice stands above the noise.
  final int db;
  final double change;

  final DateTime? sent;

  /// When its file came in, its number in that file, and how many there are;
  /// 0: the server does not say.
  final DateTime? made;
  final int place;
  final int places;

  /// Places of the words in [draft] the model was not sure of.
  final Set<int> doubt;

  /// It is in a training already.
  final bool learnt;

  String get source => sources[kind] ?? 'فایل';
}

/// Where a sound came from.
const sources = {'mic': 'ثبت شوی غږ', 'read': 'لوستل شوې جمله', 'file': 'فایل', 'radio': 'راډیو'};

class Person {
  Person(Map<String, dynamic> j)
      : id = '${j['id']}',
        name = '${j['name']}',
        on = j['on'] != false,
        last = _t(j['last']),
        invite = j['invite'] as String?,
        rights = _rights(j),
        judged = _i(j['judged']),
        open = _i(j['open']),
        days = _days(j['days']),
        waiting = Told(_m(j['waiting'])),
        yes = Told(_m(j['yes'])),
        no = Told(_m(j['no']));

  final String id;
  final String name;
  final bool on;

  final Set<Right> rights;

  bool get isOwner => id == 'owner';

  /// So many clips of others they have judged.
  final int judged;

  /// Clips they still have to correct.
  final int open;
  final List<double> days;
  final DateTime? last;

  /// What they type to come in; null for the owner.
  final String? invite;
  final Told waiting;
  final Told yes;
  final Told no;

  double get hours => waiting.hours + yes.hours + no.hours;

  /// Of a hundred clips that were judged, so many were accepted; null: none was.
  int? get accepted => yes.clips + no.clips == 0 ? null : (100 * yes.clips / (yes.clips + no.clips)).round();
}

/// Whose work waits for a judge, and who judges now.
class Queue {
  Queue(Map<String, dynamic> j)
      : people = [for (final p in (j['people'] as List? ?? const []).cast<Map<String, dynamic>>()) Person(p)],
        busy = [for (final b in (j['busy'] as List? ?? const []).cast<Map<String, dynamic>>()) (id: '${b['id']}', name: '${b['name']}', clips: _i(b['clips']))];

  /// From an older server, which tells it with all the people.
  Queue.of(List<Person> all)
      : people = [for (final p in all) if (p.waiting.clips > 0) p],
        busy = const [];

  final List<Person> people;

  /// Clips that are with other judges now; nobody else is given them.
  final List<({String id, String name, int clips})> busy;

  int get clips => people.fold(0, (a, p) => a + p.waiting.clips);
  double get hours => people.fold(0, (a, p) => a + p.waiting.hours);
}

/// A clip a yes or no came too late for: [name] judges it now (`busy`), has
/// judged it (`yes`, `no`), or has written its text anew (`anew`).
typedef Late = ({String id, String what, String name});

/// A package of clips that learn together: one that was sent, or `next`, the
/// one that is being filled.
typedef Pack = ({String id, int n, int clips});

/// A sentence to be read aloud.
class Line {
  Line(Map<String, dynamic> j)
      : id = '${j['id'] ?? ''}',
        text = '${j['text']}',
        lang = '${j['lang'] ?? 'ps'}',
        read = _i(j['read']);

  final String id;
  final String text;
  final String lang;

  /// So many people have read it.
  final int read;
}

/// A word as the model heard it in a sound that was only tried.
typedef Heard = ({String word, double from, double to, double sure});

/// What the owner decided for everybody.
class Rules {
  Rules(Map<String, dynamic> j)
      : goal = _d(j['goal']),
        daily = _i(j['daily']),
        notice = '${j['notice'] ?? ''}',
        radio = j['radio'] != false;

  final double goal;
  final int daily;
  final String notice;

  /// Everybody may correct pieces of radio, not only the owner.
  final bool radio;
}

/// What goes on in the class.
class Overview {
  Overview(Map<String, dynamic> j)
      : waiting = Told(_m(j['waiting'])),
        yes = Told(_m(j['yes'])),
        no = Told(_m(j['no'])),
        daysYes = _days(_m(j['days'])['yes']),
        daysWaiting = _days(_m(j['days'])['waiting']),
        daysNo = _days(_m(j['days'])['no']),
        people = _i(j['people']),
        active = _i(j['active']),
        lines = _i(j['lines']),
        hard = [
          for (final h in (j['hard'] as List? ?? const []).cast<Map<String, dynamic>>())
            (word: '${h['word']}', heard: '${h['heard']}', lang: '${h['lang']}', n: _i(h['n'])),
        ],
        news = [
          for (final n in (j['news'] as List? ?? const []).cast<Map<String, dynamic>>())
            (who: '${n['who']}', name: '${n['name']}', at: _t(n['at']), clips: _i(n['clips']), hours: _d(n['hours'])),
        ],
        rules = Rules(_m(j['rules']));

  final Told waiting;
  final Told yes;
  final Told no;

  /// Minutes on each of the last thirty days, by what became of them.
  final List<double> daysYes;
  final List<double> daysWaiting;
  final List<double> daysNo;
  final int people;
  final int active;
  final int lines;

  /// The words the model gets wrong most often, and what it writes there.
  final List<({String word, String heard, String lang, int n})> hard;
  final List<({String who, String name, DateTime? at, int clips, double hours})> news;
  final Rules rules;
}

/// Which clips are looked for.
class Search {
  const Search({this.states = const ['waiting', 'yes', 'no'], this.who, this.words = '', this.lang = '', this.kind = '', this.about = '', this.sort = '', this.by, this.pack = ''});

  final List<String> states;
  final String? who;
  final String words;
  final String lang;
  final String kind;

  /// `noisy`, `clean`, `same`, `changed`, `much`, `learnt` or `fresh`.
  final String about;

  /// `new`, `old`, `long`, `short`, `changed` or `noisy`.
  final String sort;

  /// Only what this person judged.
  final String? by;

  /// Only what is in this package, see [Pack].
  final String pack;

  Map<String, String> get query => {
        'state': states.join(','),
        'who': ?who,
        if (words.trim().isNotEmpty) 'q': words.trim(),
        if (lang.isNotEmpty) 'lang': lang,
        if (kind.isNotEmpty) 'kind': kind,
        if (about.isNotEmpty) 'about': about,
        if (sort.isNotEmpty) 'sort': sort,
        'by': ?by,
        if (pack.isNotEmpty) 'pack': pack,
      };
}

/// The accepted work of some people, on its way through one training: a
/// package that was sent.
class Order {
  Order(Map<String, dynamic> j)
      : id = '${j['id']}',
        n = _i(j['n']),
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

  /// Its number, the first one 1; 0 from an older server.
  final int n;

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
        next = _i(j['next']),
        orders = [for (final o in (j['orders'] as List? ?? const []).cast<Map<String, dynamic>>()) Order(o)],
        busy = j['busy'] == null ? null : '${_m(j['busy'])['machine']}'.toUpperCase();

  /// New hours that are worth one training.
  final double goal;

  /// Accepted, and in no training yet.
  final Told fresh;
  final double learnt;
  final int waiting;
  final List<({String id, String name, Told told})> people;

  /// The number of the package that is being filled.
  final int next;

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
        error = j['error'] as String?,
        heard = j['heard'] as String?,
        words = [
          for (final w in (j['words'] as List? ?? const []).cast<List<dynamic>>()) (word: '${w[0]}', from: _d(w[1]), to: _d(w[2]), sure: _d(w[3])),
        ];

  /// `coming`, `waiting`, `working`, `done` or `failed`.
  final String state;
  final int got;
  final double done;
  final int clips;
  final String? error;

  /// What the model heard of a sentence that was read aloud.
  final String? heard;

  /// What it wrote of a sound that was only tried.
  final List<Heard> words;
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
      ClassError(await whyNot(_client, base, key.startsWith('hf_') ? key : '', or));

  Future<Map<String, dynamic>> _json(String how, String path, {Map<String, String>? query, Object? body, Duration? patience}) async {
    final r = await _ask(how, path, query: query, body: body, patience: patience ?? const Duration(seconds: 40));
    try {
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw const ClassError('په دې پته کې د سمّاع ښوونځی نشته.', status: 404);
    }
  }

  static Map<String, String> get _clock => {'tz': '${DateTime.now().timeZoneOffset.inMinutes}'};

  Future<Me> me() async => Me(await _json('GET', '/me', query: _clock));

  // One's own work.
  /// [read]: the one sentence that is read aloud in it; [text]: all that is said
  /// in it; [trying]: the model writes it down, and nothing is kept.
  Future<String> newSound(String name, int size,
          {bool mic = false, List<String> langs = const [], Line? read, String text = '', bool trying = false}) async =>
      '${(await _json('POST', '/sound', body: {
            'name': name, 'size': size, 'langs': langs, 'from': mic ? 'mic' : 'file',
            if (read != null) ...{'read': read.text, 'line': read.id},
            if (text.isNotEmpty) 'text': text,
            if (trying) 'try': true,
          }))['id']}';

  Future<SoundState> putSound(String id, int at, Uint8List bytes) async => SoundState(
      await _json('PUT', '/sound/$id', query: {'at': '$at'}, body: bytes, patience: const Duration(seconds: 120)));

  Future<SoundState> soundState(String id) async => SoundState(await _json('GET', '/sound/$id'));

  Future<int> moreRadio(int n, {String? lang}) async =>
      _i((await _json('POST', '/radio', body: {'n': n, 'lang': lang}, patience: const Duration(seconds: 90)))['clips']);

  Future<({List<Piece> clips, int of})> clips(List<String> states, {String? who, int first = 0, int n = 50}) async {
    final j = await _json('GET', '/clips', query: {'state': states.join(','), 'who': ?who, 'first': '$first', 'n': '$n'});
    return (clips: [for (final c in (j['clips'] as List).cast<Map<String, dynamic>>()) Piece(c)], of: _i(j['of']));
  }

  Future<Queue> queue() async => Queue(await _json('GET', '/queue'));

  /// What waits for a yes. Nobody else is given these meanwhile.
  Future<({List<Piece> clips, int of})> review({String? who, int n = 60}) async {
    final j = await _json('GET', '/review', query: {'who': ?who, 'n': '$n'});
    return (clips: [for (final c in (j['clips'] as List).cast<Map<String, dynamic>>()) Piece(c)], of: _i(j['of']));
  }

  /// Gives back what was not judged: it is for the others now.
  Future<void> free() => _ask('DELETE', '/review');

  /// All that [who] still has to correct, however many.
  Future<List<Piece>> open({String? who}) async {
    final all = <String, Piece>{};
    while (true) {
      final got = await clips(const ['open'], who: who, first: all.length, n: 200), before = all.length;
      all.addAll({for (final p in got.clips) p.id: p});
      if (all.length >= got.of || all.length == before) return all.values.toList();
    }
  }

  Future<({List<Piece> clips, int of, double hours, List<Pack> packs})> find(Search s, {int first = 0, int n = 40}) async {
    final j = await _json('GET', '/clips', query: {...s.query, 'first': '$first', 'n': '$n'});
    return (clips: [for (final c in (j['clips'] as List).cast<Map<String, dynamic>>()) Piece(c)], of: _i(j['of']), hours: _d(j['hours']),
      packs: [for (final p in (j['packs'] as List? ?? const []).cast<Map<String, dynamic>>()) (id: '${p['id']}', n: _i(p['n']), clips: _i(p['clips']))]);
  }

  /// The sound of a clip, as a FLAC file. [seconds]: a clip that was cut is
  /// another sound to the browser too.
  Future<Uint8List> hear(String id, [double? seconds]) async =>
      (await _ask('GET', '/clip/$id/sound', query: {if (seconds != null) 's': '$seconds'})).bodyBytes;

  /// When each word of its draft is said, see `Said.of`.
  Future<List<int>> times(String id) async =>
      [for (final t in (await _json('GET', '/clip/$id/words', patience: const Duration(seconds: 90)))['at'] as List? ?? const []) _i(t)];

  /// Only the seconds between [from] and [to] stay.
  Future<Piece> cut(String id, double from, double to) async => Piece(await _json('POST', '/clip/$id/cut', body: {'from': from, 'to': to}));

  /// Words that are usually written differently, or that nobody seems to write.
  Future<List<({String word, String? better})>> spell(String text, String lang) async => [
        for (final w in ((await _json('POST', '/spell', body: {'text': text, 'lang': lang}))['words'] as List).cast<Map<String, dynamic>>())
          (word: '${w['word']}', better: w['better'] as String?),
      ];

  /// Sentences this person has not read aloud yet.
  Future<({List<Line> lines, int of})> lines({int n = 20, String lang = ''}) async {
    final j = await _json('GET', '/lines', query: {'n': '$n', if (lang.isNotEmpty) 'lang': lang});
    return (lines: [for (final l in (j['lines'] as List).cast<Map<String, dynamic>>()) Line(l)], of: _i(j['of']));
  }

  Future<Piece> write(String id, String text, String lang) async => Piece(await _json('POST', '/clip/$id', body: {'text': text, 'lang': lang}));

  Future<void> leaveOut(String id) => _ask('DELETE', '/clip/$id');

  // The owner's.
  Future<Overview> overview() async => Overview(await _json('GET', '/overview', query: _clock));

  Future<Rules> setRules({double? goal, int? daily, String? notice, bool? radio}) async =>
      Rules(await _json('POST', '/class', body: {'goal': ?goal, 'daily': ?daily, 'notice': ?notice, 'radio': ?radio}));

  Future<List<Line>> allLines() async =>
      [for (final l in ((await _json('GET', '/lines', query: {'every': 'true'}))['lines'] as List).cast<Map<String, dynamic>>()) Line(l)];

  Future<({int added, int had, int bad})> addLines(String text, String lang) async {
    final j = await _json('POST', '/lines', body: {'text': text, 'lang': lang});
    return (added: _i(j['added']), had: _i(j['had']), bad: _i(j['bad']));
  }

  Future<void> dropLines(List<String> ids) => _ask('DELETE', '/lines', body: {'ids': ids});

  Future<void> leaveMany(List<String> ids) => _ask('POST', '/leave', body: {'ids': ids});

  /// Yes or no to [ids], or to all that waits of [who]. With [seen] only to
  /// what is still as it was seen there; the others are told.
  Future<({int clips, List<Late> late})> judge({List<String> ids = const [], String? who, required bool yes, String note = '', List<Piece>? seen}) async {
    final j = await _json('POST', '/judge', body: {
      'ids': ids, 'who': who, 'yes': yes, 'note': note,
      if (seen != null) 'seen': {for (final p in seen) if (p.sent != null) p.id: p.sent!.millisecondsSinceEpoch ~/ 1000},
    });
    return (clips: _i(j['clips']), late: [for (final l in (j['late'] as List? ?? const []).cast<Map<String, dynamic>>()) (id: '${l['id']}', what: '${l['what']}', name: '${l['name']}')]);
  }

  Future<List<Person>> people() async =>
      [for (final p in ((await _json('GET', '/people', query: _clock))['people'] as List).cast<Map<String, dynamic>>()) Person(p)];

  Future<({String id, String invite})> addPerson(String name) async {
    final j = await _json('POST', '/people', body: {'name': name});
    return (id: '${j['id']}', invite: '${j['invite']}');
  }

  Future<String> changePerson(String id, {bool? on, bool newCode = false, String? name, Map<Right, bool> rights = const {}}) async =>
      '${(await _json('POST', '/people/$id', body: {'on': on, 'new_code': newCode, 'name': ?name, for (final r in rights.entries) r.key.name: r.value}))['invite']}';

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
