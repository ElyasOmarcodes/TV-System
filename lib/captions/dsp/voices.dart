import 'dart:math' as math;
import 'dart:typed_data';

/// The small picture the analyser keeps of the sound: 40 tone bands (60 to
/// 7900 Hz) for every 20 ms, one byte each, in steps of half a decibel.
///
/// It is made for the scene net anyway. Kept beside the sound, it tells
/// afterwards who spoke and whether it came over a telephone, without
/// another look at the samples.
abstract final class Sketch {
  static const bands = 40;

  /// A band's power, given as a natural logarithm.
  static int pack(double ln) => ((ln * 10 / math.ln10 + 90) * 2).round().clamp(0, 255);

  /// In dB.
  static double db(int byte) => byte / 2 - 90;
}

/// How a voice sounds: the mean and the spread of its tone colours (19
/// cepstral coefficients). Prints of the same voice can be added up.
///
/// Measured on 7 speakers of the national radio (December 2026): two
/// pieces of 5 seconds were told apart or found to be the same voice in 98
/// of 100 pairs, pieces of 10 seconds in all; for 1.5 seconds the nearest
/// known voice was the right one in 112 of 112 tries.
class VoicePrint {
  VoicePrint._(this.frames, this._sum, this._prod);

  static const _n = 19;

  /// Frames of 20 ms with voice in them.
  double frames;
  final Float64List _sum;
  final Float64List _prod; // upper triangle

  /// From frames of [Sketch.bands] bytes; the quiet third is left out.
  factory VoicePrint.of(Uint8List sketch) {
    final p = VoicePrint._(0, Float64List(_n), Float64List(_n * (_n + 1) ~/ 2));
    final n = sketch.length ~/ Sketch.bands;
    if (n == 0) return p;
    final level = Float64List(n);
    for (var i = 0; i < n; i++) {
      var s = 0;
      for (var b = 3; b < 28; b++) {
        s += sketch[i * Sketch.bands + b];
      }
      level[i] = s.toDouble();
    }
    final floor = (Float64List.fromList(level)..sort())[(n - 1) * 3 ~/ 10];
    final c = Float64List(_n);
    for (var i = 0; i < n; i++) {
      if (level[i] <= floor) continue;
      for (var k = 0; k < _n; k++) {
        var s = 0.0;
        for (var b = 0; b < Sketch.bands; b++) {
          s += sketch[i * Sketch.bands + b] * _cos[k * Sketch.bands + b];
        }
        c[k] = s;
      }
      p.frames++;
      var o = 0;
      for (var a = 0; a < _n; a++) {
        p._sum[a] += c[a];
        for (var b = a; b < _n; b++) {
          p._prod[o++] += c[a] * c[b];
        }
      }
    }
    return p;
  }

  /// Cosine table; a byte is half a dB, the coefficients are of ln(power).
  static final Float64List _cos = () {
    final t = Float64List(_n * Sketch.bands);
    final scale = math.sqrt(2 / Sketch.bands) * math.ln10 / 20;
    for (var k = 0; k < _n; k++) {
      for (var b = 0; b < Sketch.bands; b++) {
        t[k * Sketch.bands + b] = scale * math.cos(math.pi * (b + 0.5) * (k + 1) / Sketch.bands);
      }
    }
    return t;
  }();

  double get seconds => frames / 50;

  /// Takes more of the same voice in. Old sound fades (30 s are kept).
  void add(VoicePrint other) {
    const most = 1500.0;
    final all = frames + other.frames;
    final keep = all > most && other.frames < most ? ((most - other.frames) / frames).clamp(0.0, 1.0) : 1.0;
    frames = frames * keep + other.frames;
    for (var i = 0; i < _sum.length; i++) {
      _sum[i] = _sum[i] * keep + other._sum[i];
    }
    for (var i = 0; i < _prod.length; i++) {
      _prod[i] = _prod[i] * keep + other._prod[i];
    }
  }

  /// The spread of this voice, leaning on the usual one while little of it
  /// was heard.
  Float64List _spread() {
    const prior = 40.0;
    final c = Float64List(_prod.length);
    var o = 0;
    for (var a = 0; a < _n; a++) {
      for (var b = a; b < _n; b++, o++) {
        final scatter = frames > 0 ? _prod[o] - _sum[a] * _sum[b] / frames : 0.0;
        c[o] = (scatter + prior * _usual[o] / 100) / (frames + prior);
      }
    }
    return c;
  }

  /// How different two voices are: under 1 the same person, over 2.5
  /// another one; in between it depends on the station.
  double to(VoicePrint o) {
    if (frames < 1 || o.frames < 1) return double.infinity;
    final a = _spread(), b = o._spread();
    // Neighbouring frames say the same: five seconds are counted at most.
    final wa = math.min(frames, 250.0), wb = math.min(o.frames, 250.0), w = wa + wb;
    final both = Float64List(a.length);
    var i = 0;
    for (var x = 0; x < _n; x++) {
      final dx = _sum[x] / frames - o._sum[x] / o.frames;
      for (var y = x; y < _n; y++, i++) {
        final dy = _sum[y] / frames - o._sum[y] / o.frames;
        both[i] = (wa * a[i] + wb * b[i]) / w + dx * dy * wa * wb / (w * w);
      }
    }
    return _logDet(both) - (wa * _logDet(a) + wb * _logDet(b)) / w;
  }

  static double _logDet(Float64List upper) {
    final l = Float64List(_n * _n);
    var sum = 0.0;
    int at(int a, int b) => a * _n - a * (a - 1) ~/ 2 + b - a; // a <= b
    for (var j = 0; j < _n; j++) {
      var d = upper[at(j, j)];
      for (var k = 0; k < j; k++) {
        d -= l[j * _n + k] * l[j * _n + k];
      }
      final r = math.sqrt(math.max(d, 1e-9));
      l[j * _n + j] = r;
      sum += 2 * math.log(r);
      for (var i = j + 1; i < _n; i++) {
        var s = upper[at(j, i)];
        for (var k = 0; k < j; k++) {
          s -= l[i * _n + k] * l[j * _n + k];
        }
        l[i * _n + j] = s / r;
      }
    }
    return sum;
  }

  /// The spread inside one voice, averaged over ten Afghan stations
  /// (upper triangle, hundredths).
  static const _usual = [
    4676, -300, -453, -352, -134, 375, -348, -136, -69, 103, -23, -106, -66, -71, -98, 39, -99, 2, -42, 1893, 279, 75, 26, -67,
    92, -313, -160, 31, 28, 40, 14, -11, 50, -87, -16, -57, -37, 1772, 184, -335, -174, -42, -49, -229, -21, -37, 100, 53, 16,
    18, -36, -22, -43, -40, 830, -19, -102, 18, 66, 25, -97, 9, 10, 54, 13, 13, 11, 10, -7, 3, 633, 45, 64, -5, 60, 14, -30,
    -15, -19, 21, -5, 22, 1, 13, 4, 562, -68, -27, -7, 17, 58, -59, -13, -3, -18, 29, -3, 6, 2, 469, -38, 9, -20, 8, 34, -31,
    14, 12, 8, 16, 2, -3, 402, 33, -40, -17, 0, 7, -8, 6, 9, 21, 18, 5, 339, -17, 9, -25, 1, 21, -8, 19, 7, 12, 10, 289, -7,
    16, 16, 7, 17, -3, 2, -7, 3, 239, -7, 13, 7, 6, 9, -6, 4, -5, 232, -5, 24, 13, -13, 12, -14, -1, 211, -14, 22, 7, -10, 1,
    -14, 180, 0, 21, 11, -7, 3, 177, -2, 32, 4, -8, 170, 8, 30, 11, 152, 16, 23, 138, 13, 122,
  ];
}

/// What a telephone leaves of a voice.
enum PhoneSign {
  /// All of it.
  none,

  /// Nothing above 4 kHz.
  dull,

  /// Nothing below 300 Hz.
  thin,
}

/// How high and how low a voice reaches. A telephone cuts at both ends, but
/// what a station makes of a call differs, so each end alone is a sign:
///
/// - nothing above 4 kHz. Measured on real calls (BBC Dari and Pashto
///   phone-ins, a listener's voice message on Arman, a guest on Radio
///   Azadi): the tones fall by 23 dB and more within 750 Hz, and nine in
///   ten frames have nothing above the edge. Studio voices fall by 5 to
///   20 dB; old tapes and low bit rates lose the top now and then, but not
///   all of it all the time;
/// - no ground tone. Most calls to Afghan stations come over a line that
///   keeps some high tones, but below 300 Hz little is left. Measured on 14
///   calls and voice messages (national radio, Begum, Jawanan, Arman): the
///   ground tone is 12 to 30 dB under the middle of the voice; with those
///   who answered them, in the studio, it is 0 to 10 dB over it. In 25 hours
///   of 16 stations nothing else that was spoken had both this and weak
///   high tones; a mandarin farmer recorded in his field came near;
/// - words without a ground tone of their own ([lift]). Under many calls
///   music plays, and brings the low and the high tones back. But they come
///   and go with the music: when a caller speaks, only the middle rises.
///   (Callers of a quiz with music: 0 to 3 % of the rise is in the ground
///   tone, with its two presenters 55 to 85 %.)
class ToneEdge {
  final _count = Uint32List(Sketch.bands * 256);
  int frames = 0;

  // The middle and the ground tone, in the pauses (0, 2) and in the words
  // (1, 3).
  final _moves = [for (var i = 0; i < 4; i++) Uint32List(256)];

  static const _bass = 3; // 60–270 Hz
  static const _mid = (4, 23); // 300–2600 Hz
  static const _top = (32, 39); // 4600–7300 Hz

  void add(Uint8List sketch) {
    final n = sketch.length ~/ Sketch.bands;
    if (n < 10) return;
    List<int> loudest(int from, int to) => List.generate(n, (i) {
          var m = 0;
          for (var b = from; b < to; b++) {
            final v = sketch[i * Sketch.bands + b];
            if (v > m) m = v;
          }
          return m;
        });
    // Voice: at most 20 dB under the loudest, clearly over the pauses.
    final level = loudest(0, Sketch.bands);
    final s = [...level]..sort();
    final floor = math.max(s[(n - 1) * 95 ~/ 100] - 40, s[(n - 1) ~/ 10] + 12);
    final low = s[(n - 1) * 4 ~/ 10];
    for (var i = 0; i < n; i++) {
      if (level[i] <= math.min(floor, math.max(low, floor - 24))) continue;
      frames++;
      for (var b = 0; b < Sketch.bands; b++) {
        _count[b * 256 + sketch[i * Sketch.bands + b]]++;
      }
    }
    final mid = loudest(_mid.$1, _mid.$2 + 1), bass = loudest(0, _bass);
    final m = [...mid]..sort();
    final pause = m[(n - 1) * 30 ~/ 100], word = m[(n - 1) * 55 ~/ 100];
    for (var i = 0; i < n; i++) {
      if (mid[i] > pause && mid[i] < word) continue;
      final k = mid[i] >= word ? 1 : 0;
      _moves[k][mid[i]]++;
      _moves[2 + k][bass[i]]++;
    }
  }

  /// How much of the rise from the pauses to the words is in the ground
  /// tone (0: nothing), and how far that stays under the voice, in dB. Null
  /// when too little was heard, or the voice hardly rises.
  ({double share, double bass})? get lift {
    final n = _moves[1].fold(0, (s, x) => s + x);
    if (n < 45) return null;
    double median(Uint32List l) {
      var left = l.fold(0, (s, x) => s + x) / 2;
      for (var v = 0; v < 256; v++) {
        left -= l[v];
        if (left < 0) return Sketch.db(v);
      }
      return Sketch.db(255);
    }

    final m = [for (final l in _moves) median(l)];
    final rise = m[1] - m[0];
    return rise < 14 ? null : (share: (m[3] - m[2]) / rise, bass: m[3] - m[1]);
  }

  double _at(int band, double share) {
    var left = frames * share;
    for (var v = 0; v < 256; v++) {
      left -= _count[band * 256 + v];
      if (left < 0) return Sketch.db(v);
    }
    return Sketch.db(255);
  }

  /// The fall at the edge, what is above it (median, and in the best tenth
  /// of the frames) and what is left of the ground tone, in dB over the
  /// voice (mostly under it: below zero).
  ({double fall, double top, double best, double bass}) get measure {
    if (frames == 0) return (fall: 0, top: 0, best: 0, bass: 0);
    final m = [for (var b = 0; b < Sketch.bands; b++) _at(b, 0.5)];
    var voice = -200.0;
    for (var b = _mid.$1; b <= _mid.$2; b++) {
      voice = math.max(voice, m[b]);
    }
    var fall = 0.0;
    for (var i = 27; i < 33; i++) {
      fall = math.max(fall, (m[i - 1] + m[i] - m[i + 2] - m[i + 3]) / 2);
    }
    var top = 0.0, best = 0.0;
    for (var b = _top.$1; b < _top.$2; b++) {
      top += m[b] - voice;
      best += _at(b, 0.9) - voice;
    }
    const n = 7;
    var bass = -200.0;
    for (var b = 0; b < _bass; b++) {
      bass = math.max(bass, m[b]);
    }
    return (fall: fall, top: top / n, best: best / n, bass: bass - voice);
  }

  /// Null: too little was heard to say. [before]: what it was taken for
  /// until now; a little does not turn that.
  PhoneSign? telephone({PhoneSign before = PhoneSign.none}) {
    if (frames < 60) return null;
    final m = measure;
    final dull = before == PhoneSign.dull
        ? m.fall >= 19 && m.best <= -41 && m.best - m.top <= 24
        : m.fall >= 23 && m.best <= -43.5 && m.best - m.top <= 20;
    if (dull) return PhoneSign.dull;
    // (A flute or a small loudspeaker has no bass either, but is bright.)
    // Music under a call brings some bass back, but nothing of the voice.
    final thin = before == PhoneSign.thin
        ? m.bass <= -8 && m.top <= -29 || m.bass <= -4 && m.top <= -55
        : m.bass <= -12 && m.top <= -32 && m.bass + m.top <= -52;
    if (thin) return PhoneSign.thin;
    final l = lift;
    final bare = l != null &&
        (before == PhoneSign.thin //
            ? l.share <= 0.4 && l.bass <= -10 && m.top <= -20
            : l.share <= 0.2 && l.bass <= -14 && m.top <= -24);
    return bare ? PhoneSign.thin : PhoneSign.none;
  }

  /// Eight seconds and more of a voice with next to nothing at both ends:
  /// a telephone, whoever it talks with. (In 26 hours of 16 stations every
  /// one of these was a caller; without the high end, an advertisement from
  /// a bad tape was among them.)
  bool get certain {
    if (frames < 400) return false;
    final m = measure;
    return m.bass <= -14 && m.top <= -45;
  }
}

/// A voice of the programme.
class KnownVoice {
  KnownVoice(this.number, this.print);

  final int number;
  final VoicePrint print;
  PhoneSign phone = PhoneSign.none;

  /// A telephone without doubt.
  bool certain = false;

  /// Seconds it was heard with all its tones.
  double clear = 0;

  /// Seconds of plain talk.
  double talked = 0;

  /// Voices that spoke with it in one passage: surely others.
  final apart = <int>{};

  /// Where it was heard last, in samples.
  int last = 0;
}

/// What an answer says about one of its voices.
class HeardVoice {
  HeardVoice(this.print, this.edge, {this.shared = const {}});
  final VoicePrint print;
  final ToneEdge edge;

  /// Seconds of it that a passage before gave to a known voice already.
  final Map<int, double> shared;
}

/// The voices of a channel, numbered in the order they came.
///
/// A speech recognizer tells the voices of one request apart, but calls the
/// first one it hears "0" every time. Here each is found again: by the
/// seconds two requests share, else by its print.
class VoiceBook {
  final voices = <KnownVoice>[];
  int _next = 1;

  /// A voice with all its tones was heard: the station does not send
  /// everything like a telephone.
  bool wide = false;

  KnownVoice? voice(int number) {
    for (final v in voices) {
      if (v.number == number) return v;
    }
    return null;
  }

  /// How far apart pieces of the same voice, and of different voices, were
  /// on this station: a studio microphone keeps voices closer together than
  /// an old tape.
  final _same = <double>[];
  final _other = <double>[];

  double get _limit {
    if (_same.length < 3 || _other.length < 3) return 1.5;
    final s = [..._same]..sort(), o = [..._other]..sort();
    return ((s[(s.length - 1) * 9 ~/ 10] + o[(o.length - 1) ~/ 10]) / 2).clamp(1.1, 2.7);
  }

  static void _note(List<double> l, double d) {
    l.add(d);
    if (l.length > 40) l.removeAt(0);
  }

  /// The known voice that [print] is a piece of, and how far it is from it.
  (int, double)? _nearest(VoicePrint print, Set<int> taken) {
    final d = [
      for (final v in voices)
        if (!taken.contains(v.number)) (v.number, print.to(v.print)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    if (d.isEmpty) return null;
    final near = d.first.$2;
    final second = d.length > 1 ? d[1].$2 : near + 0.5;
    final limit = _limit + (print.seconds < 3 ? 0.25 : 0);
    final same = near < limit && (second - near > 0.2 || near < limit * 0.7) || near < limit + 0.9 && second - near > 1;
    return same ? d.first : null;
  }

  /// Voices that were found to be another one ([join]) in the last [meet].
  final joined = <(int, int)>[];

  /// The voice [from] was [to] all the time.
  void join(int from, int to) {
    final a = voice(from), b = voice(to);
    if (a == null || b == null) return;
    b.print.add(a.print);
    b.last = math.max(a.last, b.last);
    b.certain |= a.certain;
    b.talked += a.talked;
    b.apart.addAll(a.apart);
    voices.remove(a);
    joined.add((from, to));
  }

  /// Whose voice this is, if it is a known one. (Nothing is learnt of it.)
  int? whose(VoicePrint print) => print.seconds < 1.5 ? null : _nearest(print, const {})?.$1;

  /// How far [print] is from the nearest voice that is known to talk.
  double fromTalkers(VoicePrint print) =>
      voices.fold(double.infinity, (d, v) => v.talked < 6 ? d : math.min(d, print.to(v.print)));

  /// Gives every voice of an answer its number; null for a voice too short
  /// to be told, or a new one that is not in [known] (it will be heard once
  /// more). [at]: where the passage ends.
  Map<String, int?> meet(Map<String, HeardVoice> heard, int at, {Set<String>? known}) {
    joined.clear();
    final out = <String, int?>{};
    final taken = <int>{};
    // 1. Voices that go on from the passage before.
    final links = [
      for (final e in heard.entries)
        for (final s in e.value.shared.entries)
          if (s.value >= 1 && voice(s.key) != null) (e.key, s.key, s.value),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    for (final (label, number, _) in links) {
      if (out.containsKey(label) || taken.contains(number)) continue;
      // (The words shared may be the other person's: the print must not
      // say something else.)
      final p = heard[label]!.print;
      final d = p.to(voice(number)!.print);
      if (p.frames > 100 && d > math.max(3, _limit + 1)) continue;
      if (p.seconds > 2) _note(_same, d);
      out[label] = number;
      taken.add(number);
    }
    for (final e in heard.entries) {
      if (e.value.print.seconds < 2) continue;
      for (final v in voices) {
        // (A voice it never spoke with may be the same one, not known yet.)
        if (v.print.seconds > 2 && v.apart.contains(out[e.key])) _note(_other, e.value.print.to(v.print));
      }
    }
    // 2. Voices that come back, the surest first.
    while (true) {
      (String, int, double)? best;
      for (final e in heard.entries) {
        if (out.containsKey(e.key)) continue;
        final v = _nearest(e.value.print, taken);
        if (v != null && (best == null || v.$2 < best.$3)) best = (e.key, v.$1, v.$2);
      }
      if (best == null) break;
      out[best.$1] = best.$2;
      taken.add(best.$2);
    }
    // 3. New ones.
    for (final e in heard.entries) {
      if (out.containsKey(e.key)) continue;
      if (e.value.print.seconds < 0.8 || known != null && !known.contains(e.key)) {
        out[e.key] = null;
        continue;
      }
      final v = KnownVoice(_next++, VoicePrint.of(Uint8List(0)));
      voices.add(v);
      out[e.key] = v.number;
    }
    for (final e in out.entries) {
      final v = e.value == null ? null : voice(e.value!);
      if (v == null) continue;
      final h = heard[e.key]!;
      v.print.add(h.print);
      v.last = at;
      // Over a telephone, or not: by all that was heard of the voice now;
      // a little of it does not turn the decision.
      final now = h.edge.telephone(before: v.phone);
      if (now != null) v.phone = now;
      v.certain = v.phone != PhoneSign.none && (v.certain || h.edge.certain);
      if (now == PhoneSign.none) {
        wide = true;
        v.clear += h.edge.frames / 50;
      }
    }
    final here = {...out.values.nonNulls};
    for (final n in here) {
      voice(n)!.apart.addAll(here.where((o) => o != n));
    }
    // A voice of a few words can sound like nobody. When a long piece of
    // another one is near to it, it was that one.
    for (final e in heard.entries) {
      final v = voice(out[e.key] ?? -1);
      if (v == null || e.value.print.seconds < 10) continue;
      for (final o in [...voices]) {
        if (o.print.seconds > 8 || here.contains(o.number) || o.apart.contains(v.number)) continue;
        if ((o.phone == PhoneSign.none) == (v.phone == PhoneSign.none) && e.value.print.to(o.print) < _limit) join(o.number, v.number);
      }
    }
    if (voices.length > 24) {
      voices.sort((a, b) => b.last.compareTo(a.last));
      voices.removeRange(24, voices.length);
    }
    return out;
  }
}
