import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/quran.dart';
import 'package:tv_system/captions/text_fix.dart';

void main() {
  final q = Quran.parse(File('assets/quran.txt').readAsStringSync());

  test('the whole text is there', () => expect(q.length, greaterThan(77000)));

  test('a recitation heard in pieces is written as it stands', () {
    // What the app wrote on 23 December, line after line.
    const heard = [
      'هست و نحاس فلا تنتصران فبای آلا ربکما تکذبان', 'فاذا انشقت السماء فکانت', 'ورده کدهان', 'فیومئذ لا یسال عن', //
      'ذنبه انس ولا جان', 'فبای آلا', 'ربکما تکذبان', 'یعرف المجرمون بسیماهم', 'فیوخذ بالنواصی والاقدام', 'هذه جهنم التی',
      'یکذب بها المجرمون', 'یطوفون بینها و بین', 'حمیم ان',
    ];
    int? after;
    final out = <String>[];
    for (final h in heard) {
      final r = q.write(h, after: after)!;
      expect(r.share, greaterThan(0.9), reason: h);
      out.add(r.text);
      after = r.end;
    }
    expect(out[0], '﴿${q.words(q.write(heard[0])!.hits.first.first, q.write(heard[0])!.end)}﴾');
    expect(Quran.keyOf(out[0]), Quran.keyOf('﴿نَّارٍ وَنُحَاسٌ فَلَا تَنتَصِرَانِ فَبِأَيِّ آلَاءِ رَبِّكُمَا تُكَذِّبَانِ﴾'));
    expect(Quran.keyOf(out[2]), Quran.keyOf('وردة كالدهان'));
    expect(Quran.keyOf(out[6]), Quran.keyOf('ربكما تكذبان'));
    expect(q.write(heard[8], after: q.write(heard[7])!.end)!.place, 'الرحمن 41');
  });

  test('a verse quoted in Pashto talk', () {
    final r = q.write('په پیل کې یې فرمایلي دي ان الذین جاؤ بالافک عصبة منکم')!;
    expect(r.text, startsWith('په پیل کې یې فرمایلي دي ﴿'));
    expect(r.place, 'النور 11');
    expect(r.share, lessThan(0.7));
  });

  test('the end of one sura is not found before «بسم الله»', () {
    // («من» is the last word of a Dari song.)
    expect(q.write('ای وطن ای مسکن بابای من بسم الله الرحمن الرحیم شنونده های محترم'), isNull);
    expect(q.write('بسم الله الرحمن الرحیم')?.place, isNull);
    final r = q.write('من الجنة والناس بسم الله الرحمن الرحیم الحمد لله رب العالمین الرحمن الرحیم')!;
    expect(r.hits.last.place, startsWith('الفاتحة'));
  });

  test('writing it again changes nothing', () {
    const t = 'هغه مقصد څه دی؟ وما خلقت الجن والانس الا لیعبدون. ها؟';
    final once = q.write(t)!.text;
    expect(q.write(once)!.text, once);
  });

  test('ordinary talk is left alone', () {
    for (final t in const [
      'د کابل په ښار کې نن د هوا درجه لوړه شوې ده او خلک بهر ته وتلي دي',
      'عایشه رضي الله عنها په داسې حالت کې چې له خپل برائت نه خوشاله وه',
      'اسلامي امارت وايي چې د بیارغونې پروژې به ژر پیل شي',
      'رئیس جمهور گفت که این پروژه در ولایت هرات به زودی آغاز خواهد شد',
    ]) {
      expect(q.write(t), isNull, reason: t);
    }
  });

  test('Arabic with its signs keeps its letters', () {
    expect(fixAfghanScript('ويلي دي عَلَيْكُمَا كتاب'), 'ويلي دي عَلَيْكُمَا کتاب');
    expect(fixAfghanScript('﴿فِي ضَلَالٍ كَبِيرٍ﴾ كې'), '﴿فِي ضَلَالٍ كَبِيرٍ﴾ کې');
  });

  test('a last word cut short and a letter left over go with the recitation', () {
    final first = q.write('شواظ من نار و نحاس فلا')!;
    expect(q.write('تنتصرا', after: first.end)!.text, contains('تَنتَصِرَانِ'));
    final sky = q.write('فاذا انشقت السماء فکانت')!;
    expect(q.write('ت ورده کالدهان', after: sky.end)!.text, '﴿${q.words(sky.end, sky.end + 2)}﴾');
    // The last word heard again on the other side of the cut.
    expect(q.write('فکانت ورده کالدهان', after: sky.end)!.text, '﴿${q.words(sky.end, sky.end + 2)}﴾');
    // Elsewhere one word is just a word.
    expect(q.write('تنتصرا'), isNull);
  });
}
