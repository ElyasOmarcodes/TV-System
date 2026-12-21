/// File access for recordings (native only; web has no file system).
library;

export 'files_stub.dart' if (dart.library.io) 'files_io.dart';
