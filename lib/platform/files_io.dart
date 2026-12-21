import 'dart:io';

import 'package:path_provider/path_provider.dart';

class RecordingFile {
  RecordingFile(this.path, this.size, this.modified);
  final String path;
  final int size;
  final DateTime modified;
  String get name => path.split(Platform.pathSeparator).last;
}

const bool canRecord = true;

/// Documents/TV-System Recordings on Windows; the app's documents
/// folder on Android.
Future<String?> recordingsDir() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}TV-System Recordings');
  await dir.create(recursive: true);
  return dir.path;
}

Future<List<RecordingFile>> listRecordings() async {
  final d = await recordingsDir();
  if (d == null) return [];
  final out = <RecordingFile>[];
  await for (final e in Directory(d).list()) {
    if (e is File) {
      final st = await e.stat();
      out.add(RecordingFile(e.path, st.size, st.modified));
    }
  }
  out.sort((a, b) => b.modified.compareTo(a.modified));
  return out;
}

Future<void> deleteFile(String path) async {
  final f = File(path);
  if (await f.exists()) await f.delete();
}

Future<int> fileSize(String path) async {
  final f = File(path);
  return await f.exists() ? f.length() : 0;
}
