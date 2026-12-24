/// Turns mpv's position into the moment of the broadcast that is heard.
///
/// mpv reports a position now and then; between two reports the time is
/// carried on with the wall clock. A break in the broadcast's own
/// timestamps (adverts, an encoder restart) makes the position jump
/// although the sound goes on: such a jump is taken out again.
class PlayClock {
  PlayClock(this._now);

  final DateTime Function() _now;
  double _pos = 0;
  double _offset = 0;
  DateTime? _at;
  bool running = false;

  void reset() {
    _pos = 0;
    _offset = 0;
    _at = null;
    running = false;
  }

  void report(Duration position) {
    final now = _now();
    final p = position.inMicroseconds / 1e6;
    final at = _at;
    if (at != null) {
      final wall = now.difference(at).inMicroseconds / 1e6;
      final step = p - _pos;
      if (step < -0.5 || step > wall + 3) _offset += _pos + (running ? wall : 0) - p;
    } else if (p > 3) {
      _offset = -p; // the stream's own time does not start at 0
    }
    _pos = p;
    _at = now;
  }

  double get seconds {
    final at = _at;
    if (at == null) return 0;
    final on = running ? (_now().difference(at).inMicroseconds / 1e6).clamp(0.0, 0.7) : 0.0;
    return _pos + _offset + on;
  }
}
