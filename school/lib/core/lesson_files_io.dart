import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;

/// Recordings that are not on the server yet. They outlive the app: a voice
/// must not be lost because the line was.
class LessonFiles {
  LessonFiles(this.dir);
  final String? dir;

  Future<XFile> keep(String name, Uint8List bytes) async {
    if (dir != null) {
      try {
        await Directory(dir!).create(recursive: true);
        final f = File('$dir${Platform.pathSeparator}$name');
        await f.writeAsBytes(bytes, flush: true);
        return XFile(f.path);
      } catch (_) {} // no space left: from memory then
    }
    return XFile.fromData(bytes, name: name, mimeType: 'audio/flac');
  }

  /// What an earlier run of the app left here.
  Future<List<XFile>> left() async {
    if (dir == null) return const [];
    try {
      return [
        await for (final f in Directory(dir!).list())
          if (f is File && f.path.endsWith('.flac')) XFile(f.path),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Only what lies in our own folder: files the person chose are theirs.
  Future<void> forget(XFile f) async {
    if (dir == null || f.path.isEmpty || !File(f.path).absolute.path.startsWith(Directory(dir!).absolute.path)) return;
    try {
      await File(f.path).delete();
    } catch (_) {}
  }
}
