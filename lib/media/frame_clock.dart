import 'dart:typed_data';

/// The same for plain 16-bit mono sound, 48000 samples a second (an FM
/// receiver in this device).
class PcmClock extends FrameClock {
  static const _perSecond = 96000;

  @override
  bool get locked => bytes >= _perSecond ~/ 5;

  @override
  void add(List<int> data) {
    bytes += data.length;
    seconds = bytes / _perSecond;
  }

  @override
  (int, double)? before(int byte) => (byte & ~1, (byte & ~1) / _perSecond);

  @override
  (int, double)? at(double time) => time < 0 ? (0, 0) : before((time * _perSecond).round());
}

/// Counts the playing time of an MP3 or AAC (ADTS) stream from its frame
/// headers, so that a byte position can be turned into a time and back.
///
/// Two readers of the same radio stream then know exactly how far apart
/// they are: that is what keeps captions in step with the sound.
class FrameClock {
  /// Seconds counted so far.
  double seconds = 0;

  /// Bytes seen so far.
  int bytes = 0;

  /// Frame starts, one about every quarter second: (byte, seconds).
  final marks = <(int, double)>[];

  /// The first frame was found and followed by a second one.
  bool get locked => _run >= 2;

  int _run = 0;
  int _skip = 0; // bytes of the current frame still to pass
  final _head = Uint8List(7);
  int _have = 0;
  double _lastMark = -1;

  void add(List<int> data) {
    var i = 0;
    while (i < data.length) {
      if (_skip > 0) {
        final n = _skip < data.length - i ? _skip : data.length - i;
        _skip -= n;
        i += n;
        bytes += n;
        continue;
      }
      _head[_have++] = data[i++];
      bytes++;
      if (_have == 1 && _head[0] != 0xFF) {
        _have = 0;
        _run = 0;
        continue;
      }
      if (_have == 2 && (_head[1] & 0xE0) != 0xE0) {
        _have = _head[1] == 0xFF ? 1 : 0;
        _run = 0;
        continue;
      }
      if (_have < 7) continue;
      final f = frame(_head);
      if (f == null) {
        // Not a frame: look again one byte later.
        final rest = Uint8List.fromList(_head.sublist(1));
        _have = 0;
        _run = 0;
        bytes -= 6;
        _again(rest);
        continue;
      }
      final start = bytes - 7;
      _run++;
      if (seconds - _lastMark >= 0.25 || _lastMark < 0) {
        marks.add((start, seconds));
        _lastMark = seconds;
        if (marks.length > 2400) marks.removeRange(0, 600);
      }
      seconds += f.$2;
      _skip = f.$1 - 7;
      _have = 0;
    }
  }

  void _again(Uint8List rest) {
    for (var k = 0; k < rest.length; k++) {
      if (_have == 0 && rest[k] != 0xFF) {
        bytes++;
        continue;
      }
      _head[_have++] = rest[k];
      bytes++;
      if (_have == 2 && (_head[1] & 0xE0) != 0xE0) _have = _head[1] == 0xFF ? 1 : 0;
    }
  }

  /// The last frame start at or before [byte].
  (int, double)? before(int byte) {
    for (final m in marks.reversed) {
      if (m.$1 <= byte) return m;
    }
    return null;
  }

  /// The last frame start at or before [time].
  (int, double)? at(double time) {
    for (final m in marks.reversed) {
      if (m.$2 <= time) return m;
    }
    return marks.isEmpty ? null : marks.first;
  }

  static const _rates = [44100, 48000, 32000];
  static const _aacRates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350];
  static const _v1l3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
  static const _v1l2 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384];
  static const _v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

  /// Length in bytes and in seconds of the frame that starts with [h]
  /// (7 bytes), or null when it is no frame header.
  static (int, double)? frame(Uint8List h) {
    if (h[0] != 0xFF) return null;
    if ((h[1] & 0xF6) == 0xF0) {
      final sr = (h[2] >> 2) & 0xF;
      if (sr >= _aacRates.length) return null;
      final len = ((h[3] & 3) << 11) | (h[4] << 3) | (h[5] >> 5);
      if (len < 8) return null;
      return (len, ((h[6] & 3) + 1) * 1024 / _aacRates[sr]);
    }
    if ((h[1] & 0xE0) != 0xE0) return null;
    final version = (h[1] >> 3) & 3; // 3: MPEG-1, 2: MPEG-2, 0: MPEG-2.5
    final layer = (h[1] >> 1) & 3; // 1: III, 2: II
    final br = h[2] >> 4;
    final sr = (h[2] >> 2) & 3;
    if (version == 1 || layer == 0 || layer == 3 || br == 0 || br == 15 || sr == 3) return null;
    final v1 = version == 3;
    final rate = _rates[sr] ~/ (v1 ? 1 : version == 2 ? 2 : 4);
    final kbps = !v1 ? _v2[br] : (layer == 1 ? _v1l3[br] : _v1l2[br]);
    final samples = layer == 2 || v1 ? 1152 : 576;
    return (samples ~/ 8 * kbps * 1000 ~/ rate + ((h[2] >> 1) & 1), samples / rate);
  }
}
