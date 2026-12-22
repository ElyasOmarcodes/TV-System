/// Audio capture: decodes a stream URL to 16 kHz mono PCM blocks.
///
/// Native builds use a headless libmpv core in its own isolate
/// ([capture_io.dart]); the web preview has no capture.
library;

export 'capture_api.dart';
export 'capture_stub.dart' if (dart.library.ffi) 'capture_io.dart';
