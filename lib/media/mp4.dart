import 'dart:typed_data';

/// Makes one ordinary MP4 from pieces of a broadcast: the picture, and the
/// sound when the station sends it on its own. The time starts at zero (in
/// the broadcast it counts from some day years ago, and most players would
/// show an empty bar). Nothing is encoded again.
///
/// Null when the pieces are not of the expected kind.
Uint8List? joinMp4(Uint8List picture, [Uint8List? sound]) {
  try {
    final v = _Movie(picture);
    final a = sound == null ? null : _Movie(sound);
    if (a != null && (v.traks.length != 1 || a.traks.length != 1)) return null;
    var start = v.start;
    if (a != null && a.start < start) start = a.start;
    v.shift(start);
    a?.shift(start);
    if (a == null) return _concat([v.ftyp, v.moov, for (final f in v.parts) ...f.boxes]);

    final id = v.trackId + 1;
    a.renumber(id);
    // The movie box of the picture with the track of the sound in it.
    final body = <Uint8List>[];
    for (final b in _boxes(v.moov, 8)) {
      final data = Uint8List.sublistView(v.moov, b.at, b.end);
      if (b.type == 'mvhd') {
        ByteData.sublistView(data).setUint32(data.length - 4, id + 1); // next track
        body.add(data);
      } else if (b.type == 'mvex') {
        final extra = [
          for (final x in _boxes(a.moov, 8))
            if (x.type == 'mvex')
              for (final t in _boxes(a.moov, x.at + 8, x.end))
                if (t.type == 'trex') Uint8List.sublistView(a.moov, t.at, t.end),
        ];
        body.add(_box('mvex', [Uint8List.sublistView(data, 8), ...extra]));
      } else {
        body.add(data);
        if (b.type == 'trak') {
          final t = a.traks.first;
          body.add(Uint8List.sublistView(a.moov, t.at, t.end));
        }
      }
    }
    final parts = [...v.parts, ...a.parts]..sort((x, y) => x.time.compareTo(y.time));
    var n = 0;
    for (final p in parts) {
      p.number(++n);
    }
    return _concat([v.ftyp, _box('moov', body), for (final p in parts) ...p.boxes]);
  } catch (_) {
    return null; // cut off, or some other kind of file
  }
}

class _Box {
  const _Box(this.type, this.at, this.end);
  final String type;
  final int at;
  final int end;
}

List<_Box> _boxes(Uint8List d, int from, [int? to]) {
  final end = to ?? d.length;
  final view = ByteData.sublistView(d);
  final out = <_Box>[];
  var i = from;
  while (i + 8 <= end) {
    var n = view.getUint32(i);
    if (n == 1) n = view.getUint32(i + 8) * 0x100000000 + view.getUint32(i + 12);
    if (n < 8 || i + n > end) break;
    out.add(_Box(String.fromCharCodes(d, i + 4, i + 8), i, i + n));
    i += n;
  }
  return out;
}

_Box? _find(Uint8List d, _Box of, String type, [int skip = 8]) {
  for (final b in _boxes(d, of.at + skip, of.end)) {
    if (b.type == type) return b;
  }
  return null;
}

/// One `moof` with its `mdat`.
class _Part {
  _Part(this.moof, this.mdat, this.time);
  final Uint8List moof;
  final Uint8List mdat;

  /// Seconds.
  double time;
  List<Uint8List> get boxes => [moof, mdat];

  void number(int n) {
    final h = _find(moof, _Box('moof', 0, moof.length), 'mfhd')!;
    ByteData.sublistView(moof).setUint32(h.at + 12, n);
  }
}

class _Movie {
  _Movie(Uint8List source) {
    final d = Uint8List.fromList(source); // changed in place below
    Uint8List? moof;
    for (final b in _boxes(d, 0)) {
      final data = Uint8List.sublistView(d, b.at, b.end);
      switch (b.type) {
        case 'ftyp':
          ftyp = data;
        case 'moov':
          moov = data;
          traks = [for (final t in _boxes(data, 8)) if (t.type == 'trak') t];
          for (final t in traks) {
            final tkhd = _find(data, t, 'tkhd')!;
            final mdhd = _find(data, _find(data, t, 'mdia')!, 'mdhd')!;
            final view = ByteData.sublistView(data);
            final id = view.getUint32(tkhd.at + (data[tkhd.at + 8] == 1 ? 28 : 20));
            _scales[id] = view.getUint32(mdhd.at + (data[mdhd.at + 8] == 1 ? 28 : 20));
          }
        case 'moof':
          moof = data;
        case 'mdat':
          if (moof != null) parts.add(_Part(moof, data, _time(moof)));
          moof = null;
      }
    }
    if (parts.isEmpty) throw const FormatException('no pieces');
  }

  late final Uint8List ftyp;
  late final Uint8List moov;
  late final List<_Box> traks;
  final _scales = <int, int>{};
  final parts = <_Part>[];

  int get trackId => _scales.keys.first;
  double get start => parts.map((p) => p.time).reduce((a, b) => a < b ? a : b);

  Iterable<_Box> _trafs(Uint8List moof) => _boxes(moof, 8).where((b) => b.type == 'traf');

  int _id(Uint8List moof, _Box traf) {
    final h = _find(moof, traf, 'tfhd')!;
    // Places counted from the start of the file would be wrong afterwards.
    if (moof[h.at + 11] & 1 != 0) throw const FormatException('absolute places');
    return ByteData.sublistView(moof).getUint32(h.at + 12);
  }

  /// The time of a piece in units of its track.
  (int, int, int) _stamp(Uint8List moof, _Box traf) {
    final t = _find(moof, traf, 'tfdt')!;
    final view = ByteData.sublistView(moof);
    final long = moof[t.at + 8] == 1;
    final at = t.at + 12;
    final v = long ? view.getUint32(at) * 0x100000000 + view.getUint32(at + 4) : view.getUint32(at);
    return (v, at, long ? 8 : 4);
  }

  double _time(Uint8List moof) {
    final traf = _trafs(moof).first;
    return _stamp(moof, traf).$1 / _scales[_id(moof, traf)]!;
  }

  void shift(double seconds) {
    for (final p in parts) {
      final view = ByteData.sublistView(p.moof);
      for (final traf in _trafs(p.moof)) {
        final (v, at, n) = _stamp(p.moof, traf);
        final less = v - (seconds * _scales[_id(p.moof, traf)]!).round();
        final now = less < 0 ? 0 : less;
        if (n == 8) view.setUint32(at, now ~/ 0x100000000);
        view.setUint32(at + n - 4, now % 0x100000000);
      }
      p.time -= seconds;
    }
  }

  void renumber(int id) {
    final view = ByteData.sublistView(moov);
    for (final b in _boxes(moov, 8)) {
      if (b.type == 'trak') {
        final h = _find(moov, b, 'tkhd')!;
        view.setUint32(h.at + (moov[h.at + 8] == 1 ? 28 : 20), id);
      } else if (b.type == 'mvex') {
        final t = _find(moov, b, 'trex');
        if (t != null) view.setUint32(t.at + 12, id);
      }
    }
    for (final p in parts) {
      for (final traf in _trafs(p.moof)) {
        ByteData.sublistView(p.moof).setUint32(_find(p.moof, traf, 'tfhd')!.at + 12, id);
      }
    }
  }
}

Uint8List _box(String type, List<Uint8List> body) {
  final head = ByteData(8)..setUint32(0, 8 + body.fold<int>(0, (n, b) => n + b.length));
  for (var i = 0; i < 4; i++) {
    head.setUint8(4 + i, type.codeUnitAt(i));
  }
  return _concat([head.buffer.asUint8List(), ...body]);
}

Uint8List _concat(List<Uint8List> parts) {
  final b = BytesBuilder(copy: false);
  parts.forEach(b.add);
  return b.takeBytes();
}
