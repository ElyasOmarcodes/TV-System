import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/text_fix.dart';

void main() {
  test('a model that lost its way is told by the words it writes over and over', () {
    // All of these came for a caller to the national radio, who spoke Dari.
    for (final t in [
      'وړاندې د کورنۍ د ژوند د کورنۍ د ژوند د کورنۍ د ژوند د ژوند د ژوند د ژوند د ژوند',
      'وګړي چې د قران و سنتو په رڼا کې د ژوندون په اړه د ژوندون په اړه د ژوندون په اړه د ژوند',
      'پخپله د ژوند په هر کار کې د ژوند په هر کار کې د ژوند په هر کار کې د ژوند په هر کار کې د ژوند په هر',
      'ولسي ژوند د ژوند د ژوند د ژوند د ژوند د ژوند د ژوند',
    ]) {
      expect(looksLooped(t), isTrue, reason: t);
    }
    for (final t in [
      // What people say, and what is said in prayer.
      'این برادر این مشکل داره، این مشکل داره، این مشکل داره.',
      'ډېر ډېر ډېر مننه، ډېره مننه ستاسو',
      'لا اله الا الله لا اله الا الله لا اله الا الله لا اله الا الله',
      'سبحان الله سبحان الله سبحان الله سبحان الله',
      'بله بله بله بچه هفده ساله، شانزده ساله',
      'نه نه نه تو برت یگان نفر گوشه از من',
      'د افغانستان ملي راډیو ده او دا خبرونه دي',
      '',
    ]) {
      expect(looksLooped(t), isFalse, reason: t);
    }
  });

  test('the language of a line', () {
    expect(tongueOf('بالکل اوریدونکو محترم دقیقې از برنامه باقی مانده یک تماس اخیری می‌گیریم که کدام شنونده ما هستند'), 'fa');
    expect(tongueOf('کله چې د یو بل حقوق وپیژني نو زموږ ستونزې به حل شي'), 'ps');
    expect(tongueOf('السلام علیکم و رحمت الله'), isNull);
  });
}
