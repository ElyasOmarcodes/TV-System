import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// Plays clips of a few seconds, again and again, also slowly.
class ClipSound extends ChangeNotifier {
  ClipSound({this.enabled = true, this._speed = 1, this._loop = false});

  static const speeds = [0.5, 0.75, 1.0, 1.25, 1.5];

  /// False in widget tests (no native player there).
  final bool enabled;
  Player? _p;
  final _subs = <StreamSubscription<Object?>>[];
  bool _ended = false;
  bool _gone = false;
  int _turn = 0;

  bool playing = false;
  double _speed;
  bool _loop;

  /// Only this part is heard, 0 to 1: what stays when a clip is cut.
  (double, double)? only;

  /// Where it is, 0 to 1.
  final where = ValueNotifier<double>(0);
  double get at => where.value;
  set at(double v) => _gone ? null : where.value = v;
  Duration _length = Duration.zero;
  Duration get length => _length;

  double get speed => _speed;
  bool get loop => _loop;

  Player get _player {
    if (_p case final p?) return p;
    final p = _p = Player(configuration: const PlayerConfiguration(title: 'Sammaa', logLevel: MPVLogLevel.error));
    _subs
      ..add(p.stream.duration.listen((d) => _length = d))
      ..add(p.stream.position.listen(_moved))
      ..add(p.stream.playing.listen((v) => _tell(() => playing = v)))
      ..add(p.stream.completed.listen((v) {
        if (v) _finished();
      }));
    return p;
  }

  void _moved(Duration d) {
    if (_length <= Duration.zero || _ended) return;
    final now = (d.inMilliseconds / _length.inMilliseconds).clamp(0.0, 1.0);
    at = now; // only the picture of the sound follows this, not the whole page
    if (only case (_, final b) when playing && now >= b) _finished();
  }

  void _finished() {
    if (_loop && playing) {
      unawaited(seek(only?.$1 ?? 0));
      return;
    }
    _ended = true;
    if (only != null) unawaited(_p?.pause());
    _tell(() {
      playing = false;
      at = only?.$2 ?? 1;
    });
  }

  void _tell(void Function() change) {
    if (_gone) return;
    change();
    notifyListeners();
  }

  /// Another clip; with [play] it is heard at once.
  Future<void> open(Uint8List sound, {bool play = true, String type = 'audio/flac'}) async {
    final turn = ++_turn;
    _ended = false;
    only = null;
    _tell(() => at = 0);
    if (!enabled) return _tell(() => playing = play);
    final media = await Media.memory(sound, type: type);
    await _start(media, play, turn);
  }

  /// The person may have gone on, or left the page, before each step.
  Future<void> _start(Media media, bool play, int turn) async {
    if (turn != _turn || _gone) return;
    await _player.open(media, play: play);
    if (turn != _turn || _gone) return;
    await _player.setRate(_speed);
  }

  /// A file of this device, or of the browser.
  Future<void> openFile(String path, {bool play = true}) async {
    final turn = ++_turn;
    _ended = false;
    only = null;
    _tell(() => at = 0);
    if (!enabled) return _tell(() => playing = play);
    await _start(Media(path), play, turn);
  }

  Future<void> toggle() async {
    if (!enabled) return _tell(() => playing = !playing);
    if (_p == null) return;
    if (playing) return _player.pause();
    if (_ended || at < (only?.$1 ?? 0)) {
      _ended = false;
      await _player.seek(_length * (only?.$1 ?? 0));
    }
    if (!_gone) await _player.play();
  }

  /// To a place in the clip, 0 to 1.
  Future<void> seek(double to) async {
    _tell(() => at = to.clamp(0.0, 1.0));
    if (!enabled || _p == null) return;
    _ended = false;
    await _player.seek(_length * at);
    if (!_gone) await _player.play();
  }

  /// Some seconds back or on.
  Future<void> skip(double seconds) async {
    final long = _length.inMilliseconds / 1000;
    if (long > 0) await seek((at + seconds / long).clamp(0.0, 0.999));
  }

  Future<void> setSpeed(double v) async {
    _tell(() => _speed = v);
    if (enabled) await _p?.setRate(v);
  }

  void setLoop(bool v) => _tell(() => _loop = v);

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
    where.dispose();
    super.dispose();
  }
}
