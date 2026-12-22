import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'channel.dart';

enum PlayerStatus { idle, loading, playing, buffering, paused, error }

/// The one player that is heard. It tries a channel's sources in order:
/// a source that errors or does not start within 15 s is skipped.
class PlayerController {
  PlayerController({this.enabled = true});

  /// False in widget tests (no native player there).
  final bool enabled;

  final current = ValueNotifier<Channel?>(null);
  final status = ValueNotifier<PlayerStatus>(PlayerStatus.idle);
  final message = ValueNotifier<String?>(null);
  final muted = ValueNotifier<bool>(false);

  Player? _player;
  VideoController? _video;
  final List<StreamSubscription<Object?>> _subs = [];
  int _source = 0;
  Timer? _watchdog;
  double _volume = 100;

  String? get url {
    final c = current.value;
    if (c == null || c.sources.isEmpty) return null;
    return c.sources[_source.clamp(0, c.sources.length - 1)];
  }

  Player get _p {
    final existing = _player;
    if (existing != null) return existing;
    final p = Player(
      configuration: const PlayerConfiguration(
        title: 'TV-System',
        bufferSize: 16 * 1024 * 1024,
        logLevel: MPVLogLevel.error,
      ),
    );
    _subs
      ..add(p.stream.playing.listen((_) => _sync()))
      ..add(p.stream.buffering.listen((_) => _sync()))
      ..add(p.stream.error.listen(_onError))
      ..add(p.stream.completed.listen((done) {
        if (done && current.value != null) _next('the stream ended');
      }));
    p.setVolume(_volume);
    _player = p;
    return p;
  }

  /// Video output, made the first time a TV channel is shown.
  VideoController get video => _video ??= VideoController(_p);

  Future<void> play(Channel c) async {
    current.value = c;
    _source = 0;
    await _open();
  }

  Future<void> _open() async {
    final u = url;
    if (u == null) return;
    status.value = PlayerStatus.loading;
    message.value = null;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 15), () {
      if (status.value == PlayerStatus.loading) _next('no picture or sound in 15 s');
    });
    if (!enabled) return;
    await _p.open(Media(u), play: true);
  }

  void _onError(String e) {
    if (status.value == PlayerStatus.loading || status.value == PlayerStatus.buffering) {
      _next(e);
    } else {
      debugPrint('player: $e');
    }
  }

  void _next(String why) {
    final c = current.value;
    if (c == null) return;
    debugPrint('source ${_source + 1}/${c.sources.length} of ${c.id} failed: $why');
    if (_source + 1 < c.sources.length) {
      _source++;
      _open();
    } else {
      _watchdog?.cancel();
      status.value = PlayerStatus.error;
      message.value = 'دا چینل اوس نه چلېږي. وروسته بیا هڅه وکړئ.';
    }
  }

  void _sync() {
    final p = _player;
    if (p == null || current.value == null) return;
    if (status.value == PlayerStatus.error) return;
    final s = p.state;
    PlayerStatus next;
    if (s.buffering) {
      next = status.value == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.buffering;
    } else if (s.playing) {
      next = PlayerStatus.playing;
      _watchdog?.cancel();
    } else {
      next = status.value == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.paused;
    }
    status.value = next;
  }

  Future<void> toggle() async {
    if (status.value == PlayerStatus.error) return retry();
    if (enabled) await _p.playOrPause();
  }

  Future<void> retry() async {
    _source = 0;
    await _open();
  }

  Future<void> setVolume(double v) async {
    _volume = v;
    if (_player != null) await _p.setVolume(muted.value ? 0 : v);
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    if (_player != null) await _p.setVolume(muted.value ? 0 : _volume);
  }

  Future<void> stop() async {
    _watchdog?.cancel();
    current.value = null;
    status.value = PlayerStatus.idle;
    await _player?.stop();
  }

  Future<void> dispose() async {
    _watchdog?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _player?.dispose();
  }
}
