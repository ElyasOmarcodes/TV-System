import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// Plays clips of a few seconds, again and again, also slowly.
class ClipSound extends ChangeNotifier {
  ClipSound({this.enabled = true});

  /// False in widget tests (no native player there).
  final bool enabled;
  Player? _p;
  final _subs = <StreamSubscription<Object?>>[];
  bool _ended = false;
  bool _gone = false;
  int _turn = 0;

  bool playing = false;
  bool slow = false;

  /// Where it is, 0 to 1.
  double at = 0;
  Duration _length = Duration.zero;

  Player get _player {
    if (_p case final p?) return p;
    final p = _p = Player(configuration: const PlayerConfiguration(title: 'TV-System', logLevel: MPVLogLevel.error));
    _subs
      ..add(p.stream.duration.listen((d) => _length = d))
      ..add(p.stream.position.listen((d) {
        if (_length > Duration.zero && !_ended) _tell(() => at = (d.inMilliseconds / _length.inMilliseconds).clamp(0.0, 1.0));
      }))
      ..add(p.stream.playing.listen((v) => _tell(() => playing = v)))
      ..add(p.stream.completed.listen((v) {
        if (v) {
          _ended = true;
          _tell(() {
            playing = false;
            at = 1;
          });
        }
      }));
    return p;
  }

  void _tell(void Function() change) {
    if (_gone) return;
    change();
    notifyListeners();
  }

  /// Another clip; with [play] it is heard at once.
  Future<void> open(Uint8List flac, {bool play = true}) async {
    final turn = ++_turn;
    _ended = false;
    _tell(() => at = 0);
    if (!enabled) return _tell(() => playing = play);
    final media = await Media.memory(flac, type: 'audio/flac');
    if (turn != _turn || _gone) return;
    await _player.open(media, play: play);
    await _player.setRate(slow ? 0.75 : 1);
  }

  Future<void> toggle() async {
    if (!enabled) return _tell(() => playing = !playing);
    if (_p == null) return;
    if (playing) return _player.pause();
    if (_ended) {
      _ended = false;
      await _player.seek(Duration.zero);
    }
    await _player.play();
  }

  /// To a place in the clip, 0 to 1.
  Future<void> seek(double to) async {
    _tell(() => at = to);
    if (!enabled || _p == null) return;
    _ended = false;
    await _player.seek(_length * to);
    await _player.play();
  }

  Future<void> setSlow(bool v) async {
    _tell(() => slow = v);
    if (enabled) await _p?.setRate(v ? 0.75 : 1);
  }

  Future<void> stop() async {
    _turn++;
    _tell(() => playing = false);
    if (enabled) await _p?.pause();
  }

  @override
  void dispose() {
    _gone = true;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_p?.dispose());
    super.dispose();
  }
}
