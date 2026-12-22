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
