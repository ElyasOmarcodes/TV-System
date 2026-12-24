import 'dart:typed_data';

/// What the capture worker reports.
sealed class CaptureEvent {
  const CaptureEvent();
}

/// 100 ms of 16 kHz mono PCM.
class CapturePcm extends CaptureEvent {
  const CapturePcm(this.pcm);
  final Int16List pcm;
}

class CaptureStatus extends CaptureEvent {
  const CaptureStatus(this.state, [this.message]);
  final CaptureState state;
  final String? message;
}

enum CaptureState {
  opening,

  /// Audio is flowing.
  running,

  /// The stream ended or failed; trying again.
  retrying,

  /// Cannot capture on this device (no libmpv) or stopped for good.
  failed,
  stopped,
}

/// Starts capturing [url]. Cancel the subscription to stop.
typedef CaptureFactory = Stream<CaptureEvent> Function(String url, {String? userAgent});


/// Where the capture reads a channel from, on a clock shared with the
/// player.
abstract interface class AudioRoute {
  /// The address to capture.
  String get url;

  /// The stream time (seconds) of the first sample since the address was
  /// last opened.
  double? get origin;

  /// The stream time of the sound that is heard now; null when the player
  /// does not play this very stream.
  double? get heard;

  /// The broadcast itself (with its picture) between two stream times, and
  /// its file extension.
  Future<(Uint8List, String)?> clip(double from, double to);

  void close();
}

/// Finds the route to [url]; [from] says at which stream time the sound is
/// wanted when it is opened (again). Null: capture [url] itself.
typedef AudioRouter = Future<AudioRoute?> Function(String url, {double? Function()? from});
