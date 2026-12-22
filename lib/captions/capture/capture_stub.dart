import 'capture_api.dart';

/// The web preview cannot decode streams to PCM.
const bool captureSupported = false;

Stream<CaptureEvent> captureAudio(String url, {String? userAgent}) => Stream.value(
      const CaptureStatus(CaptureState.failed, 'ژوندی متن یوازې په Windows او Android اپ کې کار کوي'),
    );

/// Same settings as the native capture (unused on the web).
String? libmpvPathOverride;
String? captureTempDir;
