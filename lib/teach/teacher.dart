import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app/settings.dart';
import '../captions/engines/sammaa_server.dart';
import 'class_room.dart';
import 'lesson_files.dart';
import 'voice.dart';

enum SendState { sending, hearing, done, failed }

/// A recording or a file on its way to the class.
class Sending {
  Sending(this.file, this.name, {required this.mic});

  final XFile file;
  final String name;
  final bool mic;
  SendState state = SendState.sending;

  /// How much of it was sent, then how much of it was heard, 0 to 1.
  double part = 0;
  int clips = 0;
  String? error;

  /// Trying again may help.
  bool again = false;
  String? _id;

  bool get busy => state == SendState.sending || state == SendState.hearing;
}

/// This person's place in the class: who they are, what they have done and
/// what is on its way. The pages show it; [room] is asked for the rest.
class Teacher extends ChangeNotifier {
  Teacher(this.settings, {String? dir, this.client, Microphone Function()? microphone, this.pause = const Duration(seconds: 2)})
      : files = LessonFiles(dir),
        microphone = microphone ?? Microphone.new {
    settings.teachServer.addListener(_changed);
    settings.teachCode.addListener(_changed);
  }

  final Settings settings;
  final LessonFiles files;

  /// Another one in tests.
  Microphone Function() microphone;

  /// Between two questions to the server.
  final Duration pause;
  final http.Client? client;
  bool _gone = false;

  ClassRoom? _room;
  ClassRoom get room => _room ??= ClassRoom(
      settings.teachServer.value, settings.teachCode.value.isEmpty ? settings.serverToken.value.trim() : settings.teachCode.value,
      client: client);

  bool get linked => settings.teachServer.value.isNotEmpty;

  Me? me;

  /// Why [me] is not known, or not fresh.
  String? trouble;

  void _changed() {
    _room = null;
    me = null;
    trouble = null;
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
      final server = await SammaaServer.find('', token,
          client: client, name: 'sammaa-class', missing: 'ستاسو ښوونځی لا نه دی جوړ شوی. په کېګل کې د سمّاع نوټبوک یو ځل بیا وچلوئ.');
      settings.serverToken.value = token.trim();
      return await _enter(server, '', say);
    } on SammaaError catch (e) {
      return e.message;
    }
  }

  Future<String?> _enter(String server, String code, void Function(String)? say) async {
    final r = ClassRoom(server, code.isEmpty ? settings.serverToken.value.trim() : code, client: client);
    try {
      // A Space that nobody asked for two days sleeps, and needs a minute.
      final m = await _patiently(r.me, tries: 12, say: say);
      settings.teachServer.value = server;
      settings.teachCode.value = code;
      me = m;
      tell();
      unawaited(_leftBehind());
      return null;
    } on ClassError catch (e) {
      return e.message;
    }
  }

  void leave() {
    settings.teachServer.value = '';
    settings.teachCode.value = '';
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
      me = await room.me();
      trouble = null;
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

  Future<void> sendVoice(VoiceRecording v) async {
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}.${two(now.second)}';
    send(await files.keep('$stamp.flac', await v.pack()), 'غږ ${two(now.hour)}:${two(now.minute)}', mic: true);
  }

  void send(XFile f, String name, {bool mic = false}) {
    final s = Sending(f, name, mic: mic);
    sending.insert(0, s);
    unawaited(_send(s));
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

  Future<void> _send(Sending s) async {
    void now(SendState state, [double part = 0]) {
      s.state = state;
      s.part = part;
      tell();
    }

    now(SendState.sending);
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
      final String id = s._id ?? await _patiently(() => room.newSound(s.name, size, mic: s.mic));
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
        s.clips = st.clips;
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
      await refresh();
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
    settings.teachServer.removeListener(_changed);
    settings.teachCode.removeListener(_changed);
    super.dispose();
  }
}
