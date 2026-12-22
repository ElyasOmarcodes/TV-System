import 'dart:io';

import 'types.dart';

/// Appends every caption line to a text file per channel and day:
/// `<dir>/<channel>_<yyyy-mm-dd>.txt`, one `[HH:MM:SS] text` per line.
class TranscriptWriter {
  TranscriptWriter(this._dir, this.channelId, this.channelName);

  final String? _dir;
  final String channelId;
  final String channelName;
  IOSink? _sink;
  String? _day;
  String? _path;

  String? get path => _path;

  void add(CaptionLine line) {
    final dir = _dir;
    if (dir == null) return;
    final t = line.at;
    final day = '${t.year}-${_pad2(t.month)}-${_pad2(t.day)}';
    try {
      if (day != _day) {
        _sink?.close();
        Directory(dir).createSync(recursive: true);
        final safe = channelId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final file = File('$dir/${safe}_$day.txt');
        final isNew = !file.existsSync();
        _sink = file.openWrite(mode: FileMode.append);
        if (isNew) _sink!.writeln('# $channelName — $day');
        _day = day;
        _path = file.path;
      }
      final mark = line.phone ? '📞 ' : '';
      _sink!.writeln('[${_pad2(t.hour)}:${_pad2(t.minute)}:${_pad2(t.second)}] $mark${line.text}');
    } catch (_) {
      // A full disk must not stop the captions.
    }
  }

  Future<void> close() async {
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    _day = null; // a restart re-opens the file
  }

  static String _pad2(int v) => v.toString().padLeft(2, '0');
}
