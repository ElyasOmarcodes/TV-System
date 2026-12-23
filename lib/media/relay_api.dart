import 'dart:async';
import 'dart:typed_data';

/// Who reads a relayed stream.
enum RelayRole { player, capture }

/// A piece of the original broadcast, cut out of the relay's memory.
class MediaClip {
  const MediaClip(this.bytes, this.extension, this.start, this.end);
  final Uint8List bytes;

  /// 'ts', 'mp4', 'mp3' or 'aac'.
  final String extension;

  /// On the stream clock, seconds.
  final double start;
  final double end;
}

/// The server refused the stream: another try will not help now.
class RelayRefused implements Exception {
  const RelayRefused(this.status);
  final int status;
  @override
  String toString() => 'HTTP $status';
}

/// `fm://…` without a receiver to hear it.
class NoReceiver implements Exception {
  const NoReceiver(this.mhz);
  final double mhz;
  @override
  String toString() => 'no FM receiver for $mhz MHz';
}

/// The wave of an `fm://105.7` address.
double? fmWave(String url) => url.startsWith('fm://') ? double.tryParse(url.substring(5)) : null;

/// One download of a broadcast, shared by everybody who wants it.
abstract interface class RelaySource {
  /// The original address.
  String get url;

  /// The newest moment that arrived, on the stream clock (seconds).
  double get edge;

  /// Bytes downloaded so far.
  int get bytesIn;

  /// The broadcast between two moments (picture and sound when it has a
  /// picture). Null when it is no longer there.
  Future<MediaClip?> clip(double from, double to);
}

/// A local address for one reader of a [RelaySource].
abstract interface class RelayLink {
  /// Give this to mpv.
  String get url;
  RelaySource get source;

  /// Where on the stream clock the reader's time 0 is; changes when the
  /// reader opens the address again.
  double? get origin;

  void close();
}

/// Downloads each stream once and serves it to the player and to the
/// caption engine from this device (loopback only).
///
/// Three things come from that:
/// * both read the very same bytes, so the exact place of the player in
///   the caption engine's audio is known: text and sound stay together;
/// * mpv sees one quality only. By itself it opens every quality of an
///   HLS stream before it plays the first second (RTA: 14–21 s);
/// * what was broadcast in the last minute or two can be kept as evidence.
abstract interface class StreamRelay {
  bool get supported;

  /// Where an FM receiver is: `fm://105.7` is heard through it.
  String get receiver;
  set receiver(String where);

  /// How clean the FM station is that is heard, 0–1.
  Stream<double>? signalOf(String url);

  /// Returns null when this stream cannot be relayed (play it directly).
  /// Throws [RelayRefused] when the server says no.
  ///
  /// A reader begins at [from] on the stream clock, else [behind] seconds
  /// before the newest sound, as far as the station still has it.
  Future<RelayLink?> open(
    String url, {
    required RelayRole role,
    int maxBitrate,
    bool soundOnly,
    double? Function()? from,
    double behind,
  });

  /// Gets a stream ready: it will probably be opened in a moment.
  void warm(String url, {int maxBitrate, bool soundOnly, double behind});

  Future<void> close();
}
