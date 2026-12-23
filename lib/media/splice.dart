import 'dart:math';
import 'dart:typed_data';

import 'frame_clock.dart';

/// One MP3 or AAC (ADTS) frame found in a stream.
typedef SoundFrame = ({Uint8List bytes, int hash, double seconds});

/// Cuts a byte stream, coming in any pieces, into its frames.
class FrameReader {
  Uint8List _rest = Uint8List(0);
  bool _locked = false;

  /// The bytes of a frame whose end has not come yet.
  Uint8List get rest => _rest;

  List<SoundFrame> add(Uint8List data) {
    final d = _rest.isEmpty
        ? data
        : (Uint8List(_rest.length + data.length)
            ..setAll(0, _rest)
            ..setAll(_rest.length, data));
    final out = <SoundFrame>[];
    var i = 0;
    while (i + 7 <= d.length) {
      final f = d[i] == 0xFF ? FrameClock.frame(Uint8List.sublistView(d, i, i + 7)) : null;
      if (f == null) {
        _locked = false;
        i++;
        continue;
      }
      final end = i + f.$1;
      // The first frame counts once a second one follows it: the two bytes
      // of a frame start also occur inside the sound.
      if (!_locked) {
        if (end + 7 > d.length) break;
        if (d[end] != 0xFF || FrameClock.frame(Uint8List.sublistView(d, end, end + 7)) == null) {
          i++;
          continue;
        }
        _locked = true;
      }
      if (end > d.length) break;
      final bytes = Uint8List.sublistView(d, i, end);
      out.add((bytes: bytes, hash: _hash(bytes), seconds: f.$2));
      i = end;
    }
    _rest = Uint8List.fromList(Uint8List.sublistView(d, i));
    return out;
  }

  static int _hash(Uint8List b) {
    var h = 0x811C9DC5;
    for (final x in b) {
      h = ((h ^ x) * 0x01000193) & 0xFFFFFFFF;
    }
    return h ^ (b.length << 32);
  }
}

/// Joins the sound a radio server sends after a dropped connection to the
/// sound that is already here, so that no word is heard twice and none is
/// lost.
///
/// A server starts every connection with a piece of the past: 2 to 33
/// seconds at the Afghan stations (measured in December 2026). Which part
/// of it is already here is found frame by frame, not by a number of bytes:
/// one station sends 259 KB of the past, a little more than the 256 KB this
/// app once looked through, and half a minute was then heard and written
/// twice.
///
/// When a server encodes the sound anew for every listener, no frame is
/// the same. Then the clock decides: every connection starts equally far in
/// the past, so the new one starts as much later in the programme as it was
/// opened later.
class Splicer {
  Splicer({this.keep = 4600});

  /// So many frames of the past are remembered (two minutes of MP3).
  final int keep;

  final _past = <int>[];
  final _known = FrameReader();
  double _seconds = 0;

  /// A connection opened at this moment started at this place of the sound.
  DateTime? _openedAt;
  double _startedAt = 0;

  // The connection being joined.
  FrameReader? _fresh;
  DateTime? _at;
  final _waiting = <SoundFrame>[];
  List<int> _where = const []; // places in the past the last frame can have
  bool _met = false;
  double? _skip;

  /// Sound missing at the last joint, in seconds.
  double gap = 0;

  /// Sound repeated by the server at the last joint (left out), in seconds.
  double repeated = 0;

  /// Joints so far.
  int joints = 0;

  /// A new connection is being joined; nothing is passed on yet.
  bool get joining => _fresh != null;

  /// The sound that comes now is from a connection opened at [t]. The first
  /// one is simply passed on.
  void opened(DateTime t) {
    if (_past.isEmpty) {
      _openedAt = t;
      _startedAt = 0;
      return;
    }
    _at = t;
    _fresh = FrameReader();
    _waiting.clear();
    _where = const [];
    _met = false;
    _skip = null;
    gap = 0;
    repeated = 0;
  }

  /// The bytes to pass on for these new bytes (maybe none).
  Uint8List add(Uint8List data) {
    final fresh = _fresh;
    if (fresh == null) {
      _remember(data);
      return data;
    }
    final out = BytesBuilder(copy: false);
    for (final f in fresh.add(data)) {
      if (_fresh == null) {
        out.add(f.bytes);
        continue;
      }
      final give = _meet(f);
      if (give.isEmpty) continue;
      _fresh = null;
      joints++;
      out.add(_rest(give.first.bytes));
      for (final g in give.skip(1)) {
        out.add(g.bytes);
      }
    }
    if (_fresh == null) out.add(fresh.rest);
    final all = out.takeBytes();
    if (all.isNotEmpty) _remember(all);
    return all;
  }

  /// One frame of the new connection. Gives the first new frames once the
  /// joint is found, nothing before that.
  List<SoundFrame> _meet(SoundFrame f) {
    if (_skip case final skip?) {
      if (skip > f.seconds / 2) {
        _skip = skip - f.seconds;
        repeated += f.seconds;
        return const [];
      }
      return [f];
    }
    final last = _past.length - 1;
    if (_where.isNotEmpty) {
      final next = [
        for (final p in _where)
          if (p < last && _past[p + 1] == f.hash) p + 1,
      ];
      if (next.isNotEmpty) {
        _where = next;
        repeated += f.seconds;
        return const [];
      }
      if (_where.last == last) {
        // The frame before this one was the last we had: this one is new.
        _openedAt = _at;
        _startedAt = _seconds - repeated;
        return [f];
      }
      _where = const [];
    }
    _where = [
      for (var p = 0; p <= last; p++)
        if (_past[p] == f.hash) p,
    ];
    if (_where.isNotEmpty) {
      _met = true;
      repeated += f.seconds;
      for (final w in _waiting) {
        repeated += w.seconds;
      }
      _waiting.clear();
      return const [];
    }
    _waiting.add(f);
    // The same bytes would have been found by now.
    return _waiting.length < 5 ? const [] : _byClock();
  }

  List<SoundFrame> _byClock() {
    final give = [..._waiting];
    _waiting.clear();
    // The programme itself changed here.
    if (_met) return give;
    var over = _seconds - _startedAt - _at!.difference(_openedAt!).inMilliseconds / 1000;
    if (over < 0.4) {
      gap = max(0, -over);
      _startedAt -= gap;
      return give;
    }
    while (give.isNotEmpty && over > give.first.seconds / 2) {
      final f = give.removeAt(0);
      over -= f.seconds;
      repeated += f.seconds;
    }
    _skip = give.isEmpty ? over : 0;
    return give;
  }

  /// The connection broke in the middle of a frame, and its first half has
  /// been passed on. [next] is the first new frame: its other half when it
  /// is the same one, else silence fills the broken one up, so that the
  /// frames after it stay in place.
  Uint8List _rest(Uint8List next) {
    final half = _known.rest;
    if (half.isEmpty) return next;
    if (next.length > half.length) {
      var same = true;
      for (var i = 0; same && i < half.length; i++) {
        same = next[i] == half[i];
      }
      if (same) return Uint8List.sublistView(next, half.length);
    }
    final f = half.length < 7 ? null : FrameClock.frame(half);
    final fill = f == null ? 0 : max(0, f.$1 - half.length);
    return Uint8List(fill + next.length)..setAll(fill, next);
  }

  void _remember(Uint8List data) {
    for (final f in _known.add(data)) {
      _past.add(f.hash);
      _seconds += f.seconds;
    }
    if (_past.length > keep + 1000) _past.removeRange(0, _past.length - keep);
  }
}
