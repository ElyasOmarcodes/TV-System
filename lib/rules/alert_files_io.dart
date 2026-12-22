import 'dart:io';
import 'dart:typed_data';

/// The warnings folder: `alerts.json` and one file for each recording.
class AlertFiles {
  AlertFiles(this.dir);
  final String? dir;

  File _f(String name) => File('$dir${Platform.pathSeparator}$name');

  Future<String?> read() async {
    if (dir == null) return null;
    try {
      return await _f('alerts.json').readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String json) async {
    if (dir == null) return;
    try {
      await Directory(dir!).create(recursive: true);
      // First beside it: a crash in the middle must not lose the list.
      final t = _f('alerts.json.new');
      await t.writeAsString(json, flush: true);
      await t.rename(_f('alerts.json').path);
    } catch (_) {}
  }

  Future<bool> save(String name, Uint8List bytes) async {
    if (dir == null) return false;
    try {
      await Directory(dir!).create(recursive: true);
      await _f(name).writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false; // no space left
    }
  }

  Future<void> delete(String name) async {
    try {
      await _f(name).delete();
    } catch (_) {}
  }

  String? pathOf(String name) => dir == null ? null : _f(name).path;

  /// Bytes the recordings take.
  Future<int> size() async {
    if (dir == null) return 0;
    var n = 0;
    try {
      await for (final f in Directory(dir!).list()) {
        if (f is File) n += await f.length();
      }
    } catch (_) {}
    return n;
  }
}
