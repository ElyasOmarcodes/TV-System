import 'dart:io';

import 'transcript_md.dart';
import 'types.dart';

/// Appends every caption line to a text file per channel and day:
/// `<dir>/<channel>_<yyyy-mm-dd>.txt`, one `[HH:MM:SS] text` per line, and
/// the same as Markdown with speakers, songs and recitation kept apart.
class TranscriptWriter {
  TranscriptWriter(this._dir, this.channelId, this.channelName);

  final String? _dir;
  final String channelId;
  final String channelName;
  IOSink? _sink;
  IOSink? _md;
  final _script = MarkdownScript();
  String? _day;
  String? _path;

  String? get path => _path?.replaceFirst(RegExp(r'\.txt$'), '.md');

  void add(CaptionLine line) {
    final dir = _dir;
    if (dir == null) return;
    final t = line.at;
    final day = '${t.year}-${_pad2(t.month)}-${_pad2(t.day)}';
    try {
      if (day != _day) {
        _closeMd();
        _sink?.close();
        Directory(dir).createSync(recursive: true);
        final safe = channelId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final file = File('$dir/${safe}_$day.txt');
        final isNew = !file.existsSync();
        _sink = file.openWrite(mode: FileMode.append);
        if (isNew) _sink!.writeln('# $channelName — $day');
        _day = day;
        _path = file.path;
        final md = File('$dir/${safe}_$day.md');
        final first = !md.existsSync();
        _md = md.openWrite(mode: FileMode.append);
        if (first) _md!.write(MarkdownScript.title(channelName, day));
      }
      final mark = line.phone ? '📞 ' : '';
      final sung = line.manner == Manner.nasheed ? '♫ ' : '';
      _sink!.writeln('[${_pad2(t.hour)}:${_pad2(t.minute)}:${_pad2(t.second)}] $mark$sung${line.text}');
      _md!.write(_script.add(line));
    } catch (_) {
      // A full disk must not stop the captions.
    }
  }

  void _closeMd() {
    final md = _md;
    _md = null;
    if (md == null) return;
    md.write('${_script.end()}\n');
    md.close();
  }

  Future<void> close() async {
    _closeMd();
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    _day = null; // a restart re-opens the file
  }

  static String _pad2(int v) => v.toString().padLeft(2, '0');
}
