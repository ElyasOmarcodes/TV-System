import '../core/class_room.dart';

const programName = 'د سمّاع ښوونځی';

/// Numbers and times the way people here write them.
String digits(Object v) => '$v'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]).replaceAll('.', '٫');

String howMany(num v) => digits(v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1));

/// `۴۰ ثانیې`, `۱۲ دقیقې`, `۱٫۴ ساعته`.
String howLong(double hours) {
  final s = (hours * 3600).round();
  if (s > 0 && s < 60) return '${digits(s)} ثانیې';
  if (s < 3600) return '${digits((s / 60).round())} دقیقې';
  return '${howMany(hours)} ساعته';
}

String minutes(double m) => howLong(m / 60);

/// `۰۲:۱۵`
String clock(Duration d) => digits('${'${d.inMinutes}'.padLeft(2, '0')}:${'${d.inSeconds % 60}'.padLeft(2, '0')}');

String whenWas(DateTime? t, {DateTime? now}) {
  if (t == null) return 'لا یې کار نه دی پیل کړی';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 2) return 'همدا اوس';
  if (d.inHours < 1) return '${digits(d.inMinutes)} دقیقې مخکې';
  if (d.inHours < 24) return '${digits(d.inHours)} ساعته مخکې';
  return d.inDays == 1 ? 'پرون' : '${digits(d.inDays)} ورځې مخکې';
}

String date(DateTime d) => digits('${d.year}/${d.month}/${d.day}');

/// Monday first, as in [DateTime.weekday].
const weekdays = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه'];

int percent(num n, num of) => of == 0 ? 0 : (100 * n / of).round();

/// What somebody is, in one word, by what they may do.
String roleOf(bool owner, Set<Right> rights) => owner
    ? 'مدیر'
    : rights.length == Right.values.length
        ? 'مرستیال مدیر'
        : switch (rights.difference(const {Right.trust})) {
            final some when some.isEmpty => 'کارکوونکی',
            final some when some.length == 1 && some.single == Right.judge => 'کتونکی',
            _ => 'همکار، ځانګړي واکونه لري',
          };

String packName(int n) => n > 0 ? 'بسته ${digits(n)}' : 'بسته';

/// Which words of [now] are not in [before], in order.
List<bool> changed(List<String> before, List<String> now) {
  final n = before.length, m = now.length;
  final best = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  int more(int a, int b) => a > b ? a : b;
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      best[i][j] = before[i] == now[j] ? best[i + 1][j + 1] + 1 : more(best[i + 1][j], best[i][j + 1]);
    }
  }
  final out = List.filled(m, true);
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (before[i] == now[j]) {
      out[j] = false;
      i++;
      j++;
    } else if (best[i + 1][j] >= best[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

/// What one can read aloud in one breath, out of any text (as the server
/// does it, `sentences` in `classroom.py`).
List<String> sentences(String text, {int most = 18}) {
  final out = <String>{};
  for (final s in text.split(RegExp(r'[\n۔.؟?!؛;]+'))) {
    final parts = s.trim().split(RegExp(r'\s+')).length > most ? s.split(RegExp('[،,:]+')) : [s];
    for (final p in parts) {
      final words = p.replaceAll(RegExp('[«»]'), ' ').replaceAll(RegExp(r'''^[\s\-–—،,:"'()\[\]]+|[\s\-–—،,:"'()\[\]]+$'''), '').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final n = (words.length / most).ceil();
      for (var k = 0; k < n; k++) {
        final some = words.sublist(k * words.length ~/ n, (k + 1) * words.length ~/ n);
        if (some.length >= 2) out.add(some.join(' '));
      }
    }
  }
  return out.toList();
}
