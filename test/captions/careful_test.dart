import 'package:flutter_test/flutter_test.dart';
import 'package:tv_system/captions/careful.dart';
import 'package:tv_system/captions/text_fix.dart';

void main() {
  String fix(String heard, String wanted, [List<String> unsure = const []]) =>
      carefully(heard, wanted, unsure: {for (final w in unsure) foldWord(w)}).text;

  test('spelling is corrected', () {
    for (final (heard, wanted) in const [
      ('نن په کابل کی ډیر خلک راغلل', 'نن په کابل کې ډېر خلک راغلل.'),
      ('دوی کار کوی', 'دوی کار کوي'),
      ('د دغه توکه غږیږي', 'د دغه توګه غږېږي'),
      ('سرګندونه یې وکړه', 'څرګندونه یې وکړه'),
      ('دا سم ندي', 'دا سم نه دي'),
      ('هغه می رود', 'هغه می‌رود'),
      ('پېشرفت زندګی در افغانستان', 'پیشرفت زندگی در افغانستان'),
      ('د افغانستانملي راډیو', 'د افغانستان ملي راډیو'),
      ('کابل ښار اوسېدونکي', 'د کابل ښار اوسېدونکي'),
    ]) {
      expect(fix(heard, wanted), wanted);
    }
  });

  test('the meaning stays', () {
    for (final (heard, wanted) in const [
      ('وزیر دا کار وکړ', 'وزیر دا کار ونه کړ'),
      ('وزیر دا کار ونه کړ', 'وزیر دا کار وکړ'),
      ('دا خبره سمه ده', 'دا خبره سمه نه ده'),
      ('دا خبره سمه نه ده', 'دا خبره سمه ده'),
      ('او می رود', 'او نمی رود'),
      ('هغه راغی', 'هغه نه راغی'),
      ('دا کار ممکن دی', 'دا کار ناممکن دی'),
      ('پنځه کسان ووژل شول', 'پنځوس کسان ووژل شول'),
      ('په ۱۵ کورونو کې', 'په ۵۰ کورونو کې'),
      ('د کابل والي وویل', 'د کندهار والي وویل'),
      ('مشر راغی', 'مشهور راغی'),
      ('د ښوونځي زده کوونکي راغلل', 'د ښوونځي ټول زده کوونکي په خوښۍ راغلل'),
      ('د کورنیو چارو وزارت ویاند وویل', 'د کورنیو چارو وزارت وویل'),
    ]) {
      expect(fix(heard, wanted), heard, reason: wanted);
      // Not even where the model was unsure of every word.
      final all = heard.split(' ');
      if (wanted.contains('نه') || wanted.contains('نم') || heard.contains('نه') || RegExp('[۰-۹]|پنځ').hasMatch(heard)) {
        expect(fix(heard, wanted, all), heard, reason: wanted);
      }
    }
  });

  test('a word never becomes its opposite, however unsure', () {
    const heard = 'هغه بدترین عمل دا دی';
    expect(fix(heard, 'هغه بهترین عمل دا دی', heard.split(' ')), heard);
    expect(fix('حلال مال', 'حرام مال', ['حلال']), 'حلال مال');
  });

  test('full stops and commas are added', () {
    expect(fix('هغه حج کړی دی زکات یې هم ورکړی دی', 'هغه حج کړی دی، زکات یې هم ورکړی دی.'), 'هغه حج کړی دی، زکات یې هم ورکړی دی.');
  });

  test('digits may be written with other digits', () {
    expect(fix('په 15 کورونو کی', 'په ۱۵ کورونو کې'), 'په ۱۵ کورونو کې');
  });

  test('a word that was not heard well may become one that sounds alike', () {
    expect(fix('د بهرنیو چارو وزیل وویل', 'د بهرنیو چارو وزیر وویل'), 'د بهرنیو چارو وزیل وویل');
    expect(fix('د بهرنیو چارو وزیل وویل', 'د بهرنیو چارو وزیر وویل', ['وزیل']), 'د بهرنیو چارو وزیر وویل');
    expect(fix('د بهرنیو چارو وزیل وویل', 'د بهرنیو چارو رییس وویل', ['وزیل']), 'د بهرنیو چارو وزیل وویل');
  });

  test('good corrections are kept beside refused ones', () {
    expect(fix('نن په کابل کی ډیر کسان راټول شول', 'نن په کابل کې ډېر خلک راټول شول'), 'نن په کابل کې ډېر کسان راټول شول');
  });

  test('a model that writes its own text is noticed', () {
    expect(carefully('نن په کابل کې لویه غونډه جوړه شوه', 'نن په کابل کې مهم جرګه پیل وه').strayed, isTrue);
    expect(carefully('نن په کابل کی لویه غونډا جوړه شوه', 'نن په کابل کې لویه غونډه جوړه شوه').strayed, isFalse);
  });
}
