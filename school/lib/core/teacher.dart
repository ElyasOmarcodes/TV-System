import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'class_room.dart';
import 'hub.dart';
import 'keep.dart';
import 'lesson_files.dart';
import 'voice.dart';

enum SendState { sending, hearing, done, failed }

/// A recording or a file on its way to the class.
class Sending {
  Sending(this.file, this.name, {required this.mic, this.read, this.text = '', this.langs = const []});

  final XFile file;
  final String name;
  final bool mic;

  /// The one sentence that was read aloud.
  final Line? read;

  /// All that is said in it, when somebody has the text already.
  final String text;
  final List<String> langs;
  SendState state = SendState.sending;

  /// How much of it was sent, then how much of it was heard, 0 to 1.
  double part = 0;
  int clips = 0;
  String? error;

  /// What the model heard of a sentence that was read aloud.
  String? heard;

  /// Trying again may help.
  bool again = false;
  String? _id;

  bool get busy => state == SendState.sending || state == SendState.hearing;
}

/// This person's place in the class: who they are, what they have done and
/// what is on its way. The pages show it; [room] is asked for the rest.
class Teacher extends ChangeNotifier {
  Teacher(this.keep, {String? dir, this.client, Microphone Function()? microphone, this.pause = const Duration(seconds: 2)})
      : files = LessonFiles(dir),
        microphone = microphone ?? Microphone.new {
    keep.server.addListener(_changed);
    keep.code.addListener(_changed);
  }

  final Keep keep;
  final LessonFiles files;

  /// Another one in tests.
  Microphone Function() microphone;

  /// Between two questions to the server.
  final Duration pause;
  final http.Client? client;
  bool _gone = false;

  ClassRoom? _room;
  ClassRoom get room => _room ??= ClassRoom(
      keep.server.value, keep.code.value.isEmpty ? keep.token.value.trim() : keep.code.value,
      client: client);

  bool get linked => keep.server.value.isNotEmpty;

  /// Whether the server knows how to do this. One that is older does not.
  bool can(String what) => me?.can.contains(what) ?? false;

  /// The owner sees the work of everybody; this is only their own.
  String? get myself => me != null && (me!.isOwner || me!.may(Right.people)) ? (me!.id.isEmpty ? 'owner' : me!.id) : null;

  /// The work of everybody, for whom it may be: the server gives whoever is
  /// not the owner only their own, unless they ask for all.
  String? get everybody => me == null || me!.isOwner || !me!.may(Right.people) ? null : 'all';

  bool may(Right r) => me?.may(r) ?? false;

  /// Texts that were begun and not sent, by clip: one may look at another
  /// clip and come back.
  final drafts = <String, ({String text, String lang})>{};

  /// The piece that was mended last.
  Piece? mended;

  /// Corrections on their way to the server.
  final writing = <String, Future<void>>{};

  /// What is still to be corrected, without what is on its way.
  Future<List<Piece>> toCorrect() async {
    await Future.wait(writing.values.toList());
    return [for (final p in await room.open(who: myself)) if (!writing.containsKey(p.id)) p];
  }

  Timer? _looking;

  /// Asks now and then whether something new has come.
  void watch() => _looking ??= Timer.periodic(const Duration(seconds: 45), (_) {
        if (linked && !sending.any((s) => s.busy)) unawaited(refresh());
      });

  /// New work of others, since it was looked at last.
  final arrived = ValueNotifier<int>(0);

  Me? me;

  /// Why [me] is not known, or not fresh.
  String? trouble;

  void _changed() {
    _room = null;
    me = null;
    trouble = null;
    drafts.clear();
    tell();
  }

  void tell() {
    if (!_gone) notifyListeners();
  }

  // -- coming in
  /// With the invitation somebody got. Returns what went wrong.
  Future<String?> join(String typed, {void Function(String)? say}) async {
    final i = readInvite(typed);
    if (i == null) return 'دا بلنه بشپړه نه ده. ټول کوډ ولیکئ، لکه: name-class.ABCDE-FGHJK';
    return _enter(i.server, i.code, say);
  }

  /// With the owner's own token of Hugging Face.
  Future<String?> joinAsOwner(String token, {void Function(String)? say}) async {
    try {
      final server = await findClass(token, client: client);
      keep.token.value = token.trim();
      return await _enter(server, '', say);
    } on HubError catch (e) {
      return e.message;
    }
  }

  Future<String?> _enter(String server, String code, void Function(String)? say) async {
    final r = ClassRoom(server, code.isEmpty ? keep.token.value.trim() : code, client: client);
    try {
      // A Space that nobody asked for two days sleeps, and needs a minute.
      final m = await _patiently(r.me, tries: 12, say: say);
      keep.server.value = server;
      keep.code.value = code;
      me = m;
      tell();
      unawaited(_leftBehind());
      return null;
    } on ClassError catch (e) {
      return e.message;
    }
  }

  void leave() {
    keep.server.value = '';
    keep.code.value = '';
  }

  /// Asks again as long as the server is only not reached.
  Future<T> _patiently<T>(Future<T> Function() ask, {int tries = 8, void Function(String)? say}) async {
    for (var k = 1;; k++) {
      try {
        return await ask();
      } on ClassError catch (e) {
        if (!e.unreached || k >= tries || _gone) rethrow;
        say?.call(e.message);
        await Future<void>.delayed(pause * math.min(1 << (k - 1), 8));
      }
    }
  }

  Future<void>? _asking;
  Future<void> refresh() => _asking ??= _refresh().whenComplete(() => _asking = null);

  Future<void> _refresh() async {
    if (!linked) return;
    try {
      final before = me;
      final now = me = await room.me();
      trouble = null;
      if (before != null && now.may(Right.judge) && now.toJudge > before.toJudge) arrived.value = now.toJudge - before.toJudge;
      unawaited(_leftBehind());
    } on ClassError catch (e) {
      trouble = e.message;
    }
    tell();
  }

  // -- sending sound
  final sending = <Sending>[];
  bool _looked = false;

  /// Recordings an earlier run of the app could not send.
  Future<void> _leftBehind() async {
    if (_looked) return;
    _looked = true;
    for (final f in await files.left()) {
      if (!sending.any((s) => s.file.path == f.path)) send(f, 'پخوانی ثبت', mic: true);
    }
  }

  static String _two(int n) => '$n'.padLeft(2, '0');

  Future<XFile> _file(VoiceRecording v) async {
    final now = DateTime.now();
    final stamp = '${now.year}-${_two(now.month)}-${_two(now.day)} ${_two(now.hour)}.${_two(now.minute)}.${_two(now.second)}';
    return files.keep('$stamp.flac', await v.pack());
  }

  Future<void> sendVoice(VoiceRecording v, {List<String> langs = const []}) async {
    final now = DateTime.now();
    send(await _file(v), 'غږ ${_two(now.hour)}:${_two(now.minute)}', mic: true, langs: langs);
  }

  /// A sentence that was read aloud; the next one is read meanwhile.
  Future<Sending> sendRead(VoiceRecording v, Line line) async => send(await _file(v), line.text, mic: true, read: line, langs: [line.lang]);

  Sending send(XFile f, String name, {bool mic = false, Line? read, String text = '', List<String> langs = const []}) {
    final s = Sending(f, name, mic: mic, read: read, text: text, langs: langs);
    sending.insert(0, s);
    unawaited(_send(s));
    return s;
  }

  /// Asks the model what it hears; nothing is kept anywhere.
  Future<List<Heard>> tryOut(XFile f, {required void Function(SoundState?) say, List<String> langs = const []}) async {
    final size = await f.length();
    final id = await _patiently(() => room.newSound('ازموینه', size, langs: langs, trying: true));
    for (var at = 0; at < size;) {
      final bytes = await _read(f, at, math.min(size, at + ClassRoom.part));
      final st = await _patiently(() => room.putSound(id, at, bytes));
      if (st.got <= at) throw const ClassError('غږ ونه لېږل شو. بیا هڅه وکړئ.');
      at = st.got;
      say(null);
    }
    while (true) {
      final st = await _patiently(() => room.soundState(id));
      if (st.state == 'failed') throw ClassError(st.error ?? 'دا غږ ونه لوستل شو.', status: 400);
      if (st.state == 'done') return st.words;
      say(st);
      await Future<void>.delayed(pause);
      if (_gone) return const [];
    }
  }

  void retry(Sending s) {
    s.error = null;
    unawaited(_send(s));
  }

  /// Takes it off the list. A recording that never arrived is gone then.
  void drop(Sending s) {
    sending.remove(s);
    if (s.mic) unawaited(files.forget(s.file));
    tell();
  }

  /// Two at once: many short sentences must not crowd the server.
  int _under = 0;
  final _turns = <Completer<void>>[];

  Future<void> _send(Sending s) async {
    void now(SendState state, [double part = 0]) {
      s.state = state;
      s.part = part;
      tell();
    }

    now(SendState.sending);
    if (_under >= 2) {
      final turn = Completer<void>();
      _turns.add(turn);
      await turn.future;
    } else {
      _under++;
    }
    try {
      if (!_gone) await _sendNow(s, now);
    } finally {
      _turns.isEmpty ? _under-- : _turns.removeAt(0).complete();
    }
  }

  Future<void> _sendNow(Sending s, void Function(SendState state, [double part]) now) async {
    try {
      final size = await s.file.length();
      if (size == 0) throw const ClassError('دا فایل تش دی.', status: 400);
      var at = 0;
      var stuck = 0;
      if (s._id case final id?) {
        // It broke off: go on where the server is.
        try {
          at = (await _patiently(() => room.soundState(id))).got;
        } on ClassError catch (e) {
          if (e.status != 404) rethrow;
          s._id = null;
        }
      }
      final String id = s._id ?? await _patiently(() => room.newSound(s.name, size, mic: s.mic, langs: s.langs, read: s.read, text: s.text));
      s._id = id;
      while (at < size) {
        now(SendState.sending, at / size);
        final bytes = await _read(s.file, at, math.min(size, at + ClassRoom.part));
        final st = await _patiently(() => room.putSound(id, at, bytes));
        stuck = st.got > at ? 0 : stuck + 1;
        if (stuck > 3 || st.state == 'failed') break;
        at = st.got;
      }
      now(SendState.hearing);
      while (true) {
        final st = await _patiently(() => room.soundState(id));
        s
          ..clips = st.clips
          ..heard = st.heard;
        if (st.state == 'done') break;
        if (st.state == 'failed') {
          s._id = null;
          throw ClassError(st.error ?? 'دا فایل ونه لوستل شو.', status: 400);
        }
        now(SendState.hearing, st.done);
        await Future<void>.delayed(pause);
        if (_gone) return;
      }
      now(SendState.done, 1);
      if (s.mic) unawaited(files.forget(s.file));
      if (_turns.isEmpty) await refresh();
    } on ClassError catch (e) {
      s
        ..error = e.message
        ..again = e.unreached || e.status == 404 || e.status == 429;
      if (e.status == 404) s._id = null;
      now(SendState.failed);
    } catch (e) {
      debugPrint('sending: $e');
      s
        ..error = 'دا فایل ونه لوستل شو.'
        ..again = false;
      now(SendState.failed);
    }
  }

  static Future<Uint8List> _read(XFile f, int from, int to) async {
    final b = BytesBuilder(copy: false);
    await for (final part in f.openRead(from, to)) {
      b.add(part);
    }
    return b.takeBytes();
  }

  @override
  void dispose() {
    _gone = true;
    _looking?.cancel();
    arrived.dispose();
    keep.server.removeListener(_changed);
    keep.code.removeListener(_changed);
    super.dispose();
  }
}
