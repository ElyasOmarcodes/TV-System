import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;

/// The web keeps a recording only while the page is open.
class LessonFiles {
  LessonFiles(this.dir);
  final String? dir;

  Future<XFile> keep(String name, Uint8List bytes) async => XFile.fromData(bytes, name: name, mimeType: 'audio/flac');
  Future<List<XFile>> left() async => const [];
  Future<void> forget(XFile f) async {}
}
