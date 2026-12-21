class RecordingFile {
  RecordingFile(this.path, this.size, this.modified);
  final String path;
  final int size;
  final DateTime modified;
  String get name => path.split('/').last;
}

const bool canRecord = false;

Future<String?> recordingsDir() async => null;
Future<List<RecordingFile>> listRecordings() async => [];
Future<void> deleteFile(String path) async {}
Future<int> fileSize(String path) async => 0;
