/// Numbers and times the way people here write them.
String digits(Object v) => '$v'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]).replaceAll('.', '٫');

String howMany(num v) => digits(v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1));

/// `۴۰ ثانیې`, `۱۲ دقیقې`, `۱٫۴ ساعته`.
String howLong(double hours) {
  final s = (hours * 3600).round();
  if (s < 60) return '${digits(s)} ثانیې';
  if (s < 3600) return '${digits((s / 60).round())} دقیقې';
  return '${howMany(hours)} ساعته';
}

String whenWas(DateTime? t, {DateTime? now}) {
  if (t == null) return 'لا یې کار نه دی پیل کړی';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 2) return 'همدا اوس';
  if (d.inHours < 1) return '${digits(d.inMinutes)} دقیقې مخکې';
  if (d.inHours < 24) return '${digits(d.inHours)} ساعته مخکې';
  return d.inDays == 1 ? 'پرون' : '${digits(d.inDays)} ورځې مخکې';
}

int percent(int n, int of) => of == 0 ? 0 : (100 * n / of).round();
