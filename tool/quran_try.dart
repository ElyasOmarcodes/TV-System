// Shows what the Quran matcher makes of a transcript (one line of text per
// line, a leading [time] is ignored): dart run tool/quran_try.dart file.txt
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:tv_system/captions/quran.dart';

void main(List<String> args) {
  final q = Quran.parse(File('assets/quran.txt').readAsStringSync());
  final watch = Stopwatch()..start();
  int? after, around;
  var n = 0, found = 0;
  for (final line in File(args.first).readAsLinesSync()) {
    final t = line.replaceFirst(RegExp(r'^\[[\d:]+\]\s*'), '');
    if (t.trim().isEmpty) continue;
    n++;
    final r = q.write(t, after: after, around: around);
    if (r != null) found++;
    if (r != null || args.length < 2) print('${r == null ? '   ' : '***'} $t');
    if (r != null) print('    ${r.text}   [${r.place}] ${r.share.toStringAsFixed(2)}');
    around = r?.end ?? around;
    after = r?.end ?? (t.startsWith('♪') ? after : null);
  }
  print('$n lines, $found with verses, ${watch.elapsedMilliseconds} ms');
}
