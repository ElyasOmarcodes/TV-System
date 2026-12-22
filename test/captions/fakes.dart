import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/net/live_socket_api.dart';
import 'package:tv_system/captions/types.dart';

/// An in-memory Live API connection.
class FakeSocket implements LiveSocket {
  final _in = StreamController<String>.broadcast();

  /// Message kinds the client sent: setup, audio, audioStreamEnd,
  /// activityStart, activityEnd.
  final List<String> kinds = [];
  Map<String, dynamic>? setup;
  String? lastAudio;
  bool closed = false;

  @override
  int? closeCode;
  @override
  String? closeReason;

  @override
  Stream<String> get messages => _in.stream;

  int get audioCount => kinds.where((k) => k == 'audio').length;

  @override
  void send(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j.containsKey('setup')) {
      kinds.add('setup');
      setup = j['setup'] as Map<String, dynamic>;
    } else {
      final r = j['realtimeInput'] as Map<String, dynamic>;
      if (r.containsKey('audio')) {
        kinds.add('audio');
        lastAudio = (r['audio'] as Map<String, dynamic>)['data'] as String;
      } else if (r['audioStreamEnd'] == true) {
        kinds.add('audioStreamEnd');
      } else if (r.containsKey('activityStart')) {
        kinds.add('activityStart');
      } else if (r.containsKey('activityEnd')) {
        kinds.add('activityEnd');
      }
    }
  }

  void server(Map<String, Object?> m) {
    if (!_in.isClosed) _in.add(jsonEncode(m));
  }

  void serverClose(int code, String reason) {
    closeCode = code;
    closeReason = reason;
    _in.close();
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
    closeCode ??= code ?? 1000;
    if (!_in.isClosed) await _in.close();
  }
}

/// Records what the session gives it; emits what the test says.
class FakeEngine implements CaptionEngine {
  final _events = StreamController<EngineEvent>.broadcast();
  final List<AudioBlock> blocks = [];
  bool started = false;
  bool stopped = false;

  @override
  Duration? textDelay;

  @override
  String get label => 'fake';

  @override
  Stream<EngineEvent> get events => _events.stream;

  void emit(EngineEvent e) => _events.add(e);

  @override
  void add(AudioBlock block) => blocks.add(block);

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> stop() async {
    stopped = true;
    await _events.close();
  }
}

/// Music blocks sound like clear music (no voice-like swings) unless
/// [speechScore] says otherwise.
BlockInfo info({bool voiced = true, AudioScene scene = AudioScene.speech, double? speechScore}) => BlockInfo(
    db: voiced ? -20 : -70,
    voiced: voiced ? 1 : 0,
    scene: scene,
    speechScore: speechScore ?? (scene == AudioScene.music ? 0.05 : 0.8));

AudioBlock block(int i, {bool voiced = true, DateTime? at, AudioScene scene = AudioScene.speech}) =>
    AudioBlock(
      pcm: Int16List(kBlockSamples),
      startSample: i * kBlockSamples,
      info: info(voiced: voiced, scene: scene),
    )..releasedAt = at;
